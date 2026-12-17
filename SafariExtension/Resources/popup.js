let currentURL = "";

browser.tabs.query({ active: true, currentWindow: true }).then((tabs) => {
    if (tabs && tabs.length > 0 && tabs[0].url) {
        currentURL = tabs[0].url;
        document.getElementById("url").textContent = currentURL;
    } else {
        document.getElementById("url").textContent = "没拿到当前页面链接";
    }
});

document.getElementById("send").addEventListener("click", () => {
    if (!currentURL) return;
    const target = "videodownloader://parse?url=" + encodeURIComponent(currentURL);
    window.location.href = target;
});
