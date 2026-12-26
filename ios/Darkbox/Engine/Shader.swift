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
        float time;
        float lightGain;        // for film simulation: exposure, in the scale the tables were made for
        float lutSize;
        // Switches, 0 or 1.
        float showsWholeScan, hasBorder, runsAcross, dissolves, isSimulation, isReversal, showsOriginal;
    };
    struct V { float4 pos [[position]]; float2 q; };

    vertex V picture_vertex(uint i [[vertex_id]]) {
        float2 a = float2(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0);
        V o; o.pos = float4(a, 0, 1); o.q = a * .5 + .5; o.q.y = 1. - o.q.y; return o;
    }

    constexpr sampler smp(filter::linear, address::clamp_to_edge);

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
    // Random number per point, and smooth noise made from it.
    static float h(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }
    static float vn(float2 p) {
        float2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
        return mix(mix(h(i), h(i + float2(1., 0.)), f.x), mix(h(i + float2(0., 1.)), h(i + float2(1., 1.)), f.x), f.y);
    }

    fragment float4 picture_fragment(V in [[stage_in]], constant Uniforms &U [[buffer(0)]],
                                     texture2d<float> picture [[texture(0)]], texture2d<float> border [[texture(1)]],
                                     texture2d<float> printLut [[texture(2)]], texture2d<float> negativeLut [[texture(3)]]) {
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
        if (U.isSimulation > .5) {
            float3 e = senc(min(sdec(c) * U.lightGain, 1.));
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
        return float4(x + (h(fc) - .5) / 255., 1.);
    }
    """
}
