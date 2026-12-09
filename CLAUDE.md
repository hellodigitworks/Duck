# Duck rules

## Preview link and screenshots

Every output ends with the preview link. When the session is not on Swayam's Mac, also send screenshots of the preview: phone 1080x1920 and desktop 1440 wide, taken with a headless browser (Playwright).

- Preview link: open a pull request from the branch. `.github/workflows/preview.yml` deploys a preview to the `tuck` project and comments the link on the PR (`https://<branch>.tuck-2nv.pages.dev`). Page only: no server functions, so a preview cannot reach the live stats database. Production is never touched. Until the CLOUDFLARE_API_TOKEN repo secret is set, no link exists: say so at the end of the output.
- Screenshots: `node scripts/preview-shots.cjs <preview-link> shots` writes `shots/phone.png` (1080x1920) and `shots/desktop.png` (1440 wide). Cloud sessions already carry Chromium and Playwright, so install nothing. Send both files to Swayam and never commit them.
