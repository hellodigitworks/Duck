# Duck rules

## Preview link and screenshots

Every output ends with the preview link. When the session is not on Swayam's Mac, also send screenshots of the preview: phone 1080x1920 and desktop 1440 wide, taken with a headless browser (Playwright).

- Preview link: pushing any branch except main gives it `https://<branch>.duck-preview.pages.dev` (branch name lowercased, anything that is not a letter or number becomes a dash), from the preview-only Cloudflare project `duck-preview`. Its production builds are off, so it never touches the live site or any domain. Page only, no live stats.
- Screenshots: `node scripts/preview-shots.cjs <preview-link> shots` writes `shots/phone.png` (1080x1920) and `shots/desktop.png` (1440 wide). Cloud sessions already carry Chromium and Playwright, so install nothing. Send both files to Swayam and never commit them.
