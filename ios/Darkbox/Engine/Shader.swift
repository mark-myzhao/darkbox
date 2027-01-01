/// The picture shader, ported from the web version's GLSL. It is compiled at launch from source, so building the
/// app does not need Xcode's separate Metal toolchain download.
enum Shader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 row0, row1;      // screen to film coordinates
        float4 d0, slope, offset, base;
        float4 levels;          // low, high, gamma, gain
        float4 crop, window;
        float4 tone;            // saturation, contrast, window width px, window height px
        float4 emulsion;        // grain tiles across and down the picture at the film's grain size, strength of the halation
        float time;
        float lightGain;        // for film simulation: exposure, in the scale the tables were made for, or plain for a scan
        float lutSize;
        float baseOpacity;      // of the film around the picture; below 1, its holes are open
        // Switches, 0 or 1.
        float showsWholeScan, hasBorder, runsAcross, dissolves, isSimulation, isScan, isReversal, showsOriginal;
    };
    struct V { float4 pos [[position]]; float2 q; };

    vertex V picture_vertex(uint i [[vertex_id]]) {
        float2 a = float2(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0);
        V o; o.pos = float4(a, 0, 1); o.q = a * .5 + .5; o.q.y = 1. - o.q.y; return o;
    }

    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    constexpr sampler tile(filter::linear, mip_filter::linear, address::repeat);

    // Film density of a camera value, undoing the camera's tone curve.
    static float3 dens(float3 c) {
        float3 y = pow(c, float3(2.2));
        float3 x = 1. - pow(1. - min(y, float3(.9985)), float3(0.45872));
        return -log(max(x, float3(2e-4))) / 2.302585;
    }
    // sRGB to linear light and back.
    static float3 sdec(float3 v) { return mix(v / 12.92, pow((v + .055) / 1.055, float3(2.4)), step(.04045, v)); }
    static float3 senc(float3 v) { return mix(v * 12.92, 1.055 * pow(v, float3(1. / 2.4)) - .055, step(.0031308, v)); }
    // Looks a colour up in a cube of n x n x n colours that is stored as a strip of n squares.
    static float3 lut(texture2d<float> k, float3 v, float n) {
        v = clamp(v, 0., 1.);
        float b = v.b * (n - 1.), b0 = floor(b), b1 = min(b0 + 1., n - 1.);
        float2 p = float2((.5 + v.r * (n - 1.)) / (n * n), (.5 + v.g * (n - 1.)) / n);
        return mix(k.sample(smp, p + float2(b0 / n, 0.)).rgb, k.sample(smp, p + float2(b1 / n, 0.)).rgb, b - b0);
    }
    // Linear light of a photo. Highlights are clipped in it; guess that they were up to brightest times brighter.
    constant float brightest = 16.;
    // A saturated colour clips one channel without being a light, so the whole colour has to be bright too.
    static float clipped(float3 c) {
        return smoothstep(.94, 1., max(c.r, max(c.g, c.b))) * smoothstep(.45, .7, dot(c, float3(.3, .55, .15)));
    }
    static float3 light(float3 c, float guess) { return sdec(c) * (1. + (brightest - 1.) * guess * clipped(c)); }

    // Halation, first step: the photo's light, made small. It is stored as a square root to keep the faint part smooth.
    fragment float4 light_fragment(V in [[stage_in]], constant float2 &pixel [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
        // Lamps are small and far brighter than white; a wide bright area is only sky or paper.
        float dark = 0.;
        for (float y = -2.; y < 2.5; y++) for (float x = -2.; x < 2.5; x++) {
            dark += 1. - clipped(picture.sample(smp, in.q + float2(x, y) * .1, level(0)).rgb);
        }
        dark /= 25.;
        float3 sum = 0.;
        for (float y = -1.5; y < 2.; y++) for (float x = -1.5; x < 2.; x++) {
            sum += light(picture.sample(smp, in.q + float2(x, y) * .25 * pixel, level(0)).rgb, dark * dark * dark * dark);
        }
        return float4(sqrt(sum / 16. / brightest), 1.);
    }
    // Second and third step: blurred across, then down. `blur` is the step in x and y, and the radius in pixels.
    fragment float4 blur_fragment(V in [[stage_in]], constant float3 &blur [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
        float3 sum = 0.;
        float weights = 0.;
        for (float i = -7.; i < 7.5; i++) {
            float weight = exp(-i * i / (2. * blur.z * blur.z));
            float3 c = picture.sample(smp, in.q + i * blur.xy, level(0)).rgb;
            sum += weight * c * c;
            weights += weight;
        }
        return float4(sqrt(sum / weights), 1.);
    }

    // Random number per point, and smooth noise made from it.
    static float h(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }
    static float vn(float2 p) {
        float2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
        return mix(mix(h(i), h(i + float2(1., 0.)), f.x), mix(h(i + float2(0., 1.)), h(i + float2(1., 1.)), f.x), f.y);
    }

    fragment float4 picture_fragment(V in [[stage_in]], constant Uniforms &U [[buffer(0)]],
                                     texture2d<float> picture [[texture(0)]], texture2d<float> border [[texture(1)]],
                                     texture2d<float> printLut [[texture(2)]], texture2d<float> negativeLut [[texture(3)]],
                                     texture2d<float> glow [[texture(4)]], texture2d<float> grain [[texture(5)]]) {
        float2 q = in.q, fc = in.pos.xy;
        float2 wp = U.tone.zw;
        float2 p = float2(dot(U.row0.xyz, float3(q, 1.)), dot(U.row1.xyz, float3(q, 1.)));
        float2 w = (p - U.window.xy) / (U.window.zw - U.window.xy);
        float rd = min(wp.x, wp.y) * .008;
        float2 dp = (abs(w - .5) - .5) * wp;
        float sd = length(max(dp + rd, 0.)) + min(max(dp.x, dp.y) + rd, 0.) - rd;          // distance to the rounded picture window
        float im = mix(1., clamp(.5 - sd / max(1., rd * .35), 0., 1.), U.hasBorder);     // inside the picture window
        float2 wi = clamp(w, 0., 1.);
        if (U.runsAcross > .5) wi = float2(wi.y, 1. - wi.x);
        float2 uv = U.crop.xy + wi * (U.crop.zw - U.crop.xy);
        float3 c = picture.sample(smp, uv).rgb;
        float3 L = (dens(c) - U.d0.xyz) * U.slope.xyz + U.offset.xyz;
        float Y = dot(L, float3(.3, .55, .15));
        // Where red is clipped there is no trustworthy colour, so saturation is pulled in.
        float sh = clamp((dens(c).r - U.d0.x - .02) / .2, 0., 1.);
        L = float3(Y) + (L - float3(Y)) * U.tone.x * (.15 + .85 * sh);
        float3 v = clamp((L - U.levels.x) / (U.levels.y - U.levels.x), 0., 1.2);
        v = pow(v + 1e-5, float3(U.levels.z)) * U.levels.w;
        v = v / (1. + max(v - .85, 0.) * .5);
        float3 z = 2. * clamp(v, 0., 1.) - 1.;
        v += U.tone.y * (v - .5) * (1. - z * z);
        float3 pos = clamp(.015 + .975 * v, 0., 1.);
        if (U.showsWholeScan > .5) pos *= smoothstep(.12, .3, c.r);       // the holder stays black
        float3 src = c;
        float simulatedLight = 0.;
        if (U.isScan > .5) {        // colour, grain and halation are those of the real film
            pos = c = senc(min(sdec(c) * U.lightGain, 1.));
            simulatedLight = dot(c, float3(.3, .55, .15));
        } else if (U.isSimulation > .5) {
            // Halation: light scattered back from the film base, mostly into the red layer. Only what exceeds the light
            // already here counts, so even areas keep their colour.
            float3 scattered = glow.sample(smp, uv, level(0)).rgb;
            scattered = max(scattered * scattered * brightest - light(c, 1.), 0.) * float3(1., .25, 0.) * U.emulsion.z;
            float3 e = (sdec(c) + scattered) * U.lightGain;
            // Grain is uneven exposure. Little light only develops the coarse grains of a colour's fast layer; more light
            // brings in its slow layer, whose fine grains fill the gaps. Middle grey, .18 / 2.88 (the gain in luts.json), is
            // halfway.
            float3 slowShare = smoothstep(-3., 3., log2(max(e, 1e-5) * 16.));
            // A third coarser and a third finer than the film's grain size; the offset keeps the two apart in the corner.
            float3 fast = (grain.sample(tile, uv * U.emulsion.xy * .75, bias(-.5)).rgb - .5) * .9;
            float3 slow = (grain.sample(tile, uv * U.emulsion.xy * 1.5 + .5, bias(-.5)).rgb - .5) * .5;
            e = senc(min(e * exp(mix(fast, slow, slowShare)), 1.));
            pos = lut(printLut, e, U.lutSize);
            c = mix(lut(negativeLut, e, U.lutSize), pos, U.isReversal);
            simulatedLight = dot(e, float3(.3, .55, .15));
        }
        // How much light this spot got, which is how dark the negative turns.
        float n = mix(clamp((Y - U.levels.x) / (U.levels.y - U.levels.x), 0., 1.), simulatedLight, U.isSimulation);
        float g = h(floor(fc / 1.5)) - .5;
        // Border texture: R edge print, G sprocket holes, B rim of the holes.
        float3 B = border.sample(smp, p).rgb * U.hasBorder;
        float hole = B.g * (1. - im);
        c = mix(U.base.xyz * exp(-B.r * float3(1.5, 1.9, 2.3)), c, im);
        pos = mix(mix(float3(.02, .018, .016) + g * .012, float3(.99, .8, .16), B.r), pos, im);
        n = mix(B.r, n, im);
        c = mix(c, pos, U.isReversal * (1. - im));
        float dev = smoothstep(.10, .36, U.time + .04 - .08 * vn(q * float2(3., 2.2) + 7.));
        float fixing = smoothstep(.36, .5, U.time), unmasking = smoothstep(.52, .61, U.time);
        float printing = clamp((U.time - .62) / .31, 0., 1.);
        float3 film = float3(.80, .70, .66) * exp(-n * dev * float3(2.3, 2.6, 2.9) * 1.1) + g * .05 * (1. - fixing);
        float3 x = mix(film, c, smoothstep(0., 1., clamp(fixing * 1.6 - .6 * n, 0., 1.)));
        x = mix(x, mix((1. - pos) * (U.showsWholeScan > .5 ? smoothstep(.12, .3, c.r) : 1.), pos, U.isReversal), unmasking);
        x = mix(x, float3(.97, .95, .91), hole);
        pos *= 1. - hole;
        float rim = B.b * (1. - im);
        x = mix(x, x * .55, rim * .8);
        pos = mix(pos, float3(.4, .23, .1), rim * .75);
        float lum = dot(pos, float3(.3, .55, .15));
        // Print: the paper starts white and the shadows come up first.
        float3 xp = mix(mix(x, float3(.84, .82, .78), .7 * smoothstep(0., .4, printing)), pos,
                        smoothstep(0., 1., clamp((printing - .12) / .88 * 1.75 - .75 * sqrt(lum), 0., 1.)));
        x = mix(xp, mix(x, pos, smoothstep(0., 1., printing)), max(U.dissolves, U.isReversal));
        x = mix(x, mix(pos, src, im), U.showsOriginal);
        float opacity = U.baseOpacity < 1. ? mix(mix(U.baseOpacity, 1., B.r) * (1. - B.g), 1., im) : 1.;
        return float4((x + (h(fc) - .5) / 255.) * opacity, opacity);
    }

    // The camera's finder for focusing by hand. Has to match `FinderLook`.
    struct Finder {
        float2 visible;         // part of the live picture that the finder shows
        float aspect;           // width by height of the finder
        float shift;            // how far the prisms move the picture, in finder widths
        // Switches, 0 or 1.
        float hasMicroprisms;
        float isBlind;          // the sharp lens position is not known
        float2 weights;         // of red and blue in the picture's brightness
    };
    // Like a real focusing screen: prisms in the middle move the picture sideways as long as it is out of focus. A split
    // image has two, one above the other; a microprism field has many small pyramids, which break the picture up.
    fragment float4 finder_fragment(V in [[stage_in]], constant Finder &F [[buffer(0)]],
                                    texture2d<float> brightness [[texture(0)]], texture2d<float> colour [[texture(1)]]) {
        const float radius = .15, pyramid = .02;
        float2 p = (in.q - .5) * float2(1., 1. / F.aspect);      // in finder widths
        float2 move = 0.;
        float edge = length(p) - radius;
        if (edge < 0.) {
            if (F.hasMicroprisms > .5) {
                const float2x2 turn = float2x2(float2(.7071, .7071), float2(-.7071, .7071));
                float2 l = fract(turn * p / pyramid) - .5;
                float2 side = abs(l.x) > abs(l.y) ? float2(sign(l.x), 0.) : float2(0., sign(l.y));
                move = transpose(turn) * side * F.shift;
            } else {
                move.x = p.y < 0. ? F.shift : -F.shift;
            }
        }
        float2 uv = .5 + (p + move) * float2(1., F.aspect) * F.visible;
        uv = float2(uv.y, 1. - uv.x);       // the camera's pictures lie on their side
        float y = brightness.sample(smp, uv).r;
        float2 rb = y + 2. * (1. - F.weights) * (colour.sample(smp, uv).gr - 128. / 255.);
        float3 c = saturate(float3(rb.x, (y - dot(F.weights, rb)) / (1. - F.weights.x - F.weights.y), rb.y));
        if (edge < 0.) c *= 1. - .6 * F.isBlind;        // real prisms also turn dark when they cannot be used
        return float4(mix(c, float3(1.), .5 * (1. - smoothstep(.001, .003, abs(edge)))), 1.);
    }
    """
}
