# Contributing

Bug reports, ideas and pull requests are welcome.

## Reporting a bug

Open an issue with your MacBook Pro model, your macOS version, which mode you were using, and what happened. macOS updates can break LogoLite, so the exact macOS version matters.

## Changing the code

1. Fork the repo and make a branch.
2. Edit `app/LogoLite.swift`, which holds the whole app.
3. Run `bash app/build.sh` to build it. This replaces any copy of LogoLite in your Applications folder and opens the new one.
4. Test on a MacBook Pro with the glowing logo. Check that quitting LogoLite hands the logo back to macOS.
5. Open a pull request saying what changed and which Mac and macOS version you tested on.

Please leave `site/LogoLite.dmg` out of pull requests. It is rebuilt for each release.

By contributing, you agree that your work is released under the [MIT License](LICENSE).
