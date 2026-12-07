# PAL 0.9.5

All of PAL in one update: the Mac app, the Android app and your PAL itself. PAL now installs on many more kinds of computer, can use model servers you run yourself, and setting up PAL on a Mac is steadier from start to finish.

## New

- [box] PAL installs on many more kinds of computer: NVIDIA graphics (one card or several), Radeon and Intel graphics, Ryzen and Strix Halo machines, DGX Spark, Jetson, Windows with WSL2, virtual machines, arm64 servers and Raspberry Pi. On hardware nobody has tried PAL on yet, the installer says what it found and installs anyway.
- [mac] [android] **Your own model servers**, in Settings › Models › Advanced (admins): run a model server yourself (llama.cpp, Ollama, LM Studio, vLLM or whisper.cpp) and PAL uses it in place of its own, for any of its models. Test the address, use it, or go back to PAL's own. "Find servers on this machine" lists the ones PAL can see.
- [mac] "Run PAL on this Mac", and installing PAL on a Linux computer over SSH, no longer stop on hardware PAL hasn't been tested on: a warning says what was found, and Install anyway carries on. If a part of PAL then doesn't start, "How to set it up yourself" shows what to install.
- [mac] A Mac that is its own PAL Host can use another PAL on your network: "Use a different PAL" on the sign-in screen and in Settings › This Mac, and "Use PAL on this Mac" to come back.
- [android] The first Android app since 0.9.1. It brings what the apps gained in 0.9.2, 0.9.3 and this release to your phone, with every fix since.

## Better

- [box] On a Mac, PAL is one login item, PAL Host, instead of a row for each of its parts.
- [box] Every Mac uses one PAL configuration, sized to its memory by the setup you choose. A Mac already running PAL moves to it by itself.
- [box] When a part of PAL asks for a device this computer doesn't have, PAL starts it without, instead of stopping the whole install.
- [box] On a Mac, the Calendar app on your phone reaches your PAL's calendars.
- [mac] The main window opens roomy, fitted to your screen.
- [mac] Setup's wait shows the time left at the speed it is going, and doesn't count again what is already on your PAL.
- [mac] Every setup step with a microphone waits until PAL can hear you. If PAL's hearing is still starting when you say your name, setup says so and listens again.
- [mac] Reading your files holds setup up for three minutes at most; PAL carries on reading afterwards. "Just looking" reads the sample documents only.
- [mac] Today draws your day on the first visit, and shows its shape while it loads.
- [mac] A sheet or dialog covers the whole window, sidebar and Ask bar too.
- [mac] VoiceOver: setup's buttons and Dictate are buttons of their own, and each Needs-you title reads as a heading.

## Fixed

- [box] [mac] Installing PAL on a Mac from the app goes all the way through. It no longer stops at "cannot open ./release/install.sh", and trying again no longer says "This Mac runs PAL from a source checkout".
- [box] [mac] An install that stops now says so in the app, instead of setup waiting for ever.
- [box] A first install on a slow connection no longer stops because PAL's browser took a while to start.
- [box] PAL's voice no longer goes quiet for good after a line is cut off part way, which left setup reading in the Mac's own voice.
- [box] PAL's model servers on a Mac no longer leave a crash report each time they stop.
- [mac] A Mac that is its own PAL Host finds its PAL again after moving to another network, instead of "Your PAL isn't answering".
- [mac] Signing out on a Mac that is its own PAL Host no longer ends at "Can't reach PAL on this Mac" with only Try again.
- [mac] Quit and reopen, after making this Mac your PAL Host, reopens PAL.
- [mac] Opening PAL again part way through setup carries on, instead of failing to sign in.
- [mac] A reply PAL can't lay out is shown as plain text, instead of failing.
- [mac] Layout fixes: the install bar's 100% stays on one line, the terms card has no empty band, the fifth file name on the reading card is whole, the Listening card fits, lit headlines keep their descenders, and "No chats yet." no longer shows over a Commands row that has chats.
