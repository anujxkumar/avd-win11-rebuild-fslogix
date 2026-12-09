# UAT plan — Windows 11 AVD

Tester: ________  Date: ________  Session host: ________

| # | Test | Steps | Expected | Pass/Fail | Notes |
|---|---|---|---|---|---|
| 1 | Sign-in | Open Windows App / Remote Desktop client, launch the desktop | Desktop in under ~60 s, no temporary profile message | | |
| 2 | Profile roams | Change wallpaper, sign out, sign in again (lands on another host) | Setting kept | | |
| 3 | Outlook | Open Outlook, send and receive | Opens without "setting up" or a password prompt | | |
| 4 | Teams | Open Teams, start a call | Signed in, audio/video redirected | | |
| 5 | OneDrive | Open File Explorer → Desktop/Documents | Files present, OneDrive icons shown | | |
| 6 | Line-of-business apps | Open each app on the app list | Opens and connects to its data | | |
| 7 | Printing | Print a test page to the usual printer | Prints | | |
| 8 | Mapped drives | Open the mapped drives | Accessible | | |
| 9 | Idle limit | Leave the session idle past the agreed time | Session disconnects | | |
| 10 | Sign-out | Sign out | Completes in under ~30 s; container detaches | | |

Sign-off: ____________________ (client)   ____________________ (engineer)
