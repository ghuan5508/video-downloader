browser.runtime.onMessage.addListener((request, sender, sendResponse) => {
    sendResponse({ ok: true });
});
