
// Inserted by build.mjs after the bridge. English for the texts that the shell adds or that a
// patch splits up, in upstream's own tables.
Object.assign(EN, {
  '正在载入': 'Loading',
  '重新载入': 'Reload',
  '知道了': 'OK',
  '有新版本': 'There is a new version',
  '存到手机': 'Save to phone',
  '画面丢失了': 'The picture was lost',
  '这张读不出来': 'This picture cannot be read',
  '原图读不出来': 'The original cannot be read',
  '已在另一个窗口打开': 'Open in another window',
  '空间不够，新照片没有存下': 'Out of space, the new photos are not stored',
  '新照片没有存下，正在重试': 'The new photos are not stored yet, trying again',
  '上次的照片没有读出来，现在的改动不会保存': 'Your photos could not be read, and changes will not be saved',
  '刚才那张没有拍上，请再拍一次': 'That shot was not taken. Take it again',
  '、': ', ',
  '、ZCOOL QingKe HuangYou、Bricolage Grotesque、Noto Sans SC，SIL OFL 1.1': ', ZCOOL QingKe HuangYou, Bricolage Grotesque, Noto Sans SC; SIL OFL 1.1'
});
ENR.push([/^(\d+) 张没有冲出来，留在待冲扫的卷里$/, m => `${m[1]} did not develop and stay in the roll to develop`]);
setLang(lang);
