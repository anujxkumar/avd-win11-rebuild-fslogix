# Folder Redirection → OneDrive Known Folder Move

Goal: remove a Folder Redirection GPO without losing data, then let OneDrive move Desktop, Documents and Pictures into each user's OneDrive.

## Before you start
- [ ] Every user has a OneDrive licence and has signed in to OneDrive once.
- [ ] The OneDrive sync app is current on the session hosts / PCs (per-machine install on AVD).
- [ ] You know the redirected path, e.g. `\\fileserver\Redirect$\%USERNAME%\Documents`.
- [ ] Two pilot users from different departments are agreed.

## Step 1 — Back up the redirected data
On the file server:
```cmd
robocopy "D:\Redirect$" "E:\FR-Backup" /E /COPY:DAT /DCOPY:T /R:1 /W:1 /MT:16 /LOG:E:\FR-Backup.log
```

## Step 2 — Change the GPO, don't unlink it yet
GPMC → edit the Folder Redirection GPO → User Configuration → Policies → Windows Settings → Folder Redirection. For each redirected folder → Properties → **Settings** tab:
- **Policy Removal:** *Redirect the folder back to the local user profile location when policy is removed*
- Leave **Move the contents of [folder] to the new location** ticked

Wait for AD replication.

## Step 3 — Pilot the removal
1. Remove the pilot users from the GPO scope (security filtering or a deny group).
2. Pilot user: `gpupdate /force`, sign out, sign in. The move back happens at sign-in and can take a while for large folders.
3. Check: `Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'` shows local paths (`%USERPROFILE%\Documents`), and the files are there.

## Step 4 — Turn on KFM
GPO (OneDrive ADMX) → Computer Configuration → Administrative Templates → OneDrive:
- **Silently move Windows known folders to OneDrive** → Enabled, tenant ID, choose Desktop/Documents/Pictures
- **Silently sign in users to the OneDrive sync app with their Windows credentials** → Enabled
- Optional: **Prevent users from redirecting their Windows known folders to their PC** → Enabled

Pilot user signs out/in; OneDrive shows the folders as backed up.

## Step 5 — Everyone
Repeat steps 3–4 in groups, then unlink the Folder Redirection GPO and keep the backup for the agreed period.

## Gotchas
- Files open during sign-in can stay on the server; check the pilot user's old UNC folder is empty before you move on.
- Very large Documents folders take hours to upload; plan bandwidth.
- On AVD, OneDrive Files On-Demand keeps the profile container small; don't pin whole folders offline.

## References
- [Deploy Folder Redirection with Offline Files](https://learn.microsoft.com/windows-server/storage/folder-redirection/deploy-folder-redirection)
- [Redirect Windows known folders to OneDrive](https://learn.microsoft.com/sharepoint/redirect-known-folders)
- [OneDrive policies (Group Policy)](https://learn.microsoft.com/sharepoint/use-group-policy)
