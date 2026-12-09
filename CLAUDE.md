# Duck rules

## Preview link and screenshots

Every output ends with the preview link. When the session is not on Swayam's Mac, also send screenshots of the preview: phone 1080x1920 and desktop 1440 wide, taken with a headless browser (Playwright).

- Preview link: None yet. This repo's Cloudflare project (`tuck`) is a direct upload with no Git connection, so a pushed branch gets no link. Say so at the end of the output. Do not connect it or deploy it unless Swayam asks.
- Screenshots: `node scripts/preview-shots.cjs <preview-link> shots` writes `shots/phone.png` (1080x1920) and `shots/desktop.png` (1440 wide). Cloud sessions already carry Chromium and Playwright, so install nothing. Send both files to Swayam and never commit them.
