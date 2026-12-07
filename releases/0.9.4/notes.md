# PAL 0.9.4

An update for your PAL itself: setting up PAL on a Mac from the app now goes all the way through. The Mac app stays on 0.9.3.

## Better

- [box] Setting up PAL on a Mac from the app asks for an administrator's password in macOS's own window. On a standard account, an administrator types their own name and password there.
- [box] On a Mac, PAL leaves the graphics memory setting alone when macOS already gives it enough.
- [box] Setup's progress bar knows how much there is to download before it starts (models, apps and the parts PAL builds), so it moves steadily and never goes backwards.
- [box] During setup, PAL's voice downloads once you've chosen your setup, and the steps where PAL speaks wait for it, so you always hear PAL's own voice.

## Fixed

- [box] Setting up PAL on a Mac from the app finishes: once it's paired, you choose the password you sign in to PAL with, and you're signed in. Setup no longer stops at "PAL on this Mac didn't answer about signing in" or "Your PAL refused this".
- [box] On a slow connection, setting up PAL on a Mac downloads the speech model once, instead of up to three times.
