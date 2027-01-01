# LogoLite

A small menu bar app that controls the glowing logo on MacBook Pro models that have one: switch it on or off, set its brightness, or use Breathe and Music (pulses to the bass) modes.

Download page: https://logolite.byhb.uk

Free and open source. Needs a MacBook Pro with the glowing logo and macOS 14.2 or later.

## Build it yourself

You need the Xcode Command Line Tools (`xcode-select --install`). Then run:

```bash
git clone https://github.com/HarrisonBaileyWebDesign/logolite.git
cd logolite
bash app/build.sh
```

This builds LogoLite, replaces any copy in your Applications folder and opens it.

## Repo layout

- `app/LogoLite.swift` — the whole app (SwiftUI menu bar extra)
- `app/build.sh` — developer build: compiles and moves LogoLite.app into /Applications
- `app/package.sh` — release build: compiles, adds the icon and writes `site/LogoLite.dmg`
- `app/make_icon.swift` — draws the app icon
- `site/` — the static download page served by Cloudflare (see `wrangler.jsonc`)

## Releasing a new version

1. Bump `VERSION` in `app/package.sh` (and the version text in `site/index.html`).
2. Run `bash app/package.sh` on a Mac with Xcode Command Line Tools.
3. Commit `site/LogoLite.dmg` and push. Cloudflare redeploys automatically.

## How it works

LogoLite talks to macOS's brightness service (CoreBrightness, a private framework):

- `LEBacklightMode` — 0 = logo off, 1 = on
- `LEPWMBrightnessNitsMapping` — the table macOS uses to turn screen brightness into logo brightness; LogoLite scales it to dim or boost the logo, and restores the original when it quits
- `LEPWMFollowTau` — shortened in Music mode so the logo falls quickly between beats

Music mode listens with a Core Audio process tap (audio only, no screen recording), low-pass filters at ~120 Hz and flashes on sudden jumps in bass energy.

These are undocumented and could change in any macOS update. Not affiliated with Apple.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE)
