let currentURL = "";

const PAN_HOSTS = [
    ["pan.baidu.com", "百度网盘"],
    ["pan.quark.cn", "夸克网盘"],
    ["aliyundrive.com", "阿里云盘"],
    ["alipan.com", "阿里云盘"],
    ["123pan.com", "123云盘"],
    ["123684.com", "123云盘"],
    ["123865.com", "123云盘"],
    ["123592.com", "123云盘"],
    ["lanzou", "蓝奏云"],
    ["drive.uc.cn", "UC网盘"],
    ["pan.xunlei.com", "迅雷云盘"],
    ["cloud.189.cn", "天翼云盘"],
    ["ctfile.com", "城通网盘"],
    ["yun.139.com", "移动云盘"],
    ["guangyapan.com", "光鸭云盘"]
];

const VIDEO_HOSTS = [
    ["bilibili.com", "B站"],
    ["b23.tv", "B站"],
    ["douyin.com", "抖音"],
    ["iesdouyin.com", "抖音"],
    ["xiaohongshu.com", "小红书"],
    ["xhslink.com", "小红书"],
    ["kuaishou.com", "快手"],
    ["weibo.com", "微博"],
    ["weibo.cn", "微博"],
    ["twitter.com", "X"],
    ["x.com", "X"],
    ["tiktok.com", "TikTok"],
    ["youtube.com", "YouTube"],
    ["youtu.be", "YouTube"]
];

function detectKind(url) {
    for (const [host, name] of PAN_HOSTS) {
        if (url.includes(host)) return name + "链接，点下面去网盘页下载";
    }
    for (const [host, name] of VIDEO_HOSTS) {
        if (url.includes(host)) return name + "视频，点下面去视频页解析";
    }
    return "当前页面链接，点下面发回 App 解析";
}

browser.tabs.query({ active: true, currentWindow: true }).then((tabs) => {
    if (tabs && tabs.length > 0 && tabs[0].url) {
        currentURL = tabs[0].url;
        document.getElementById("url").textContent = currentURL;
        document.getElementById("kind").textContent = detectKind(currentURL);
    } else {
        document.getElementById("url").textContent = "没拿到当前页面链接";
        document.getElementById("kind").textContent = "";
    }
});

document.getElementById("send").addEventListener("click", () => {
    if (!currentURL) return;
    const target = "videodownloader://parse?url=" + encodeURIComponent(currentURL);
    window.location.href = target;
});
