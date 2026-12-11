# Azure Virtual Desktop: Windows 10 → Windows 11 rebuild with FSLogix and OneDrive KFM

> **Use this when:** an existing pooled AVD environment on Windows 10 multi-session has to move to Windows 11 multi-session, users have profile or sign-in problems (FSLogix attach failures, Outlook freezing, Office asking to sign in again), and legacy Folder Redirection should be replaced by OneDrive Known Folder Move.
> **Platforms:** Azure Virtual Desktop, Windows 11 Enterprise multi-session, FSLogix, Azure Files (AD DS authentication), Azure Compute Gallery, OneDrive, Group Policy · **Effort:** ~50–65 h over 4–5 weeks · **Risk:** Medium (profiles and sign-in)
>
> **Try it:** [Interactive simulation: AVD Windows 11 rebuild](https://anujxkumar.github.io/avd.html), practise the console steps in a safe, modelled environment.

> [!NOTE]
> **In plain words:** Azure Virtual Desktop gives people a Windows desktop that runs in Microsoft's cloud and opens from any computer. This guide moves such a setup from Windows 10 to Windows 11, fixes the classic "my profile didn't load" and "Outlook keeps freezing" problems with FSLogix (which keeps each person's settings in one portable container), and replaces old folder redirection with OneDrive.
>
> **Who it helps:** Teams that run a shared cloud desktop for remote staff or thin clients.  
> **What you end up with:** Users on fresh Windows 11 desktops with fast, reliable profiles, files syncing through OneDrive, and the old Windows 10 machines deleted.  
> **Real-world size:** About 50–65 hours of work over 4–5 weeks.

**At a glance**

```mermaid
flowchart LR
  A["Windows 11 multi-session<br/>golden image"] --> B["Capture to<br/>Compute Gallery"]
  B --> C["New session hosts<br/>in host pool"]
  C --> D["FSLogix profile containers<br/>on Azure Files"]
  C --> E["OneDrive Known Folder<br/>Move replaces redirection"]
  D --> F["Users sign in"]
  E --> F
  F --> G["Drain and remove<br/>Windows 10 hosts"]
```

## See it in action

[![Azure Virtual Desktop Windows 11 rebuild simulation](https://anujxkumar.github.io/assets/shot-avd-brief.jpg)](https://anujxkumar.github.io/avd.html)

*Azure Virtual Desktop Windows 11 rebuild simulation. The simulation uses a fictional company (Contoso) and runs in your browser. [Try it yourself](https://anujxkumar.github.io/avd.html) (free, no sign-up).*

## Contents
- [Repository contents](#repository-contents)
- [1. Overview & scope](#1-overview--scope)
- [2. Review / discovery](#2-review--discovery)
- [3. Planning](#3-planning)
- [4. Deployment / configuration](#4-deployment--configuration)
- [5. Validation & testing](#5-validation--testing)
- [6. Rollback](#6-rollback)
- [7. Findings & exceptions](#7-findings--exceptions)
- [8. Lessons learned](#8-lessons-learned)
- [9. Close-out](#9-close-out)
- [References](#references)

## Repository contents
| Path | What it is | Used in |
|---|---|---|
| [`scripts/Get-FSLogixHealth.ps1`](scripts/Get-FSLogixHealth.ps1) | Read-only check on a session host: FSLogix version, profile settings, share reachability, attached VHDs, last log errors | [2. Review](#2-review--discovery), [5. Validation](#5-validation--testing) |
| [`scripts/Set-FSLogixProfileConfig.ps1`](scripts/Set-FSLogixProfileConfig.ps1) | Writes the recommended profile-container registry values (with `-WhatIf`) | [Phase 3](#phase-3--fslogix-on-the-new-hosts) |
| [`scripts/Mount-ProfileReadOnly.ps1`](scripts/Mount-ProfileReadOnly.ps1) | Mounts an old profile VHD(X) read-only so a user's Desktop/Documents can be copied back, then detaches it | [Phase 6](#phase-6--recover-data-from-old-containers-if-needed) |
| [`docs/folder-redirection-to-onedrive-kfm.md`](docs/folder-redirection-to-onedrive-kfm.md) | Safe order to remove Folder Redirection and move to OneDrive Known Folder Move | [Phase 1](#phase-1--folder-redirection--onedrive-kfm) |
| [`docs/golden-image-patching.md`](docs/golden-image-patching.md) | Monthly patch cycle for the golden image with Azure Compute Gallery | [Phase 2](#phase-2--golden-image-and-host-pool) |
| [`templates/project-plan.csv`](templates/project-plan.csv) | Week-by-week plan (phase, activity, owner, dependency, user impact) | [3. Planning](#3-planning) |
| [`templates/uat-plan.md`](templates/uat-plan.md) | UAT test cases for pilot users | [5. Validation](#5-validation--testing) |

---

## 1. Overview & scope
| In scope | Out of scope |
|---|---|
| New Windows 11 multi-session host pool, golden image, FSLogix profile containers on Azure Files, OneDrive KFM replacing Folder Redirection, session time limits, decommissioning the Windows 10 pool | App re-packaging (MSIX app attach), Intune enrollment of session hosts, changing the identity model |

**End state:** users sign in to Windows 11 session hosts with one FSLogix profile container per user, Desktop/Documents/Pictures sync through OneDrive, the old Windows 10 pool is drained and deleted.

---

## 2. Review / discovery
Collect from the current environment before you design anything:

| Item | How |
|---|---|
| Host pool type, size, VM SKU, disk type | Azure portal → Azure Virtual Desktop → Host pools; VM blade |
| FSLogix version on each host | `Get-ItemProperty HKLM:\SOFTWARE\FSLogix\Apps -Name InstallVersion` |
| FSLogix settings (and whether they come from GPO or the image) | `reg query HKLM\SOFTWARE\FSLogix\Profiles` and `reg query HKLM\SOFTWARE\Policies\FSLogix /s` |
| ODFC container in use? | `reg query HKLM\SOFTWARE\FSLogix\ODFC` and `HKLM\SOFTWARE\Policies\FSLogix\ODFC` |
| Profile share, identity-based auth, RBAC and NTFS permissions | Storage account → File shares → Configuration; `icacls \\<account>.file.core.windows.net\<share>` |
| Folder Redirection GPO (which folders, target path, "move contents" setting) | GPMC → the GPO → User Configuration → Policies → Windows Settings → Folder Redirection |
| Apps installed directly on hosts vs in the image | Compare `Get-Package` on a host with the image build notes |

Run the health check on one host per pool and keep the output:
```powershell
# On a session host, as administrator
.\scripts\Get-FSLogixHealth.ps1 -ProfileShare '\\stprofiles.file.core.windows.net\profiles' |
    Out-File C:\Temp\fslogix-health-before.txt
```

**Questions for the client**
1. Which apps need to be in the image, and who owns the licence media (accounting and line-of-business apps are the usual blockers)?
2. Can we enforce idle/disconnect limits, and what values?
3. Which users are the pilot group, and when are the maintenance windows?
4. Is OneDrive already licensed and in use for all users?

---

## 3. Planning
| Decision | Recommendation | Why |
|---|---|---|
| Container type | **Profile container only** (no separate ODFC container) | Microsoft's recommended single-container configuration; the profile container already includes Office data |
| FSLogix version | One version on **all** hosts of a pool, installed in the image | Mixed versions across hosts caused attach and Outlook problems in this project |
| New share vs existing share | **New share (or new folder) for the Windows 11 pool** | Lets you roll back to the Windows 10 pool with untouched containers |
| Identity data | Leave `RoamIdentity` at its default (0) | Microsoft recommends real SSO instead; don't enable it on Entra-joined or Intune-managed hosts |
| User folders | OneDrive KFM instead of Folder Redirection | Removes the UNC dependency and keeps data in the user's OneDrive |
| Session limits | GPO: idle 60 min → disconnect, disconnected 120 min → sign out (agree values with the client) | Frees containers for the next sign-in |
| Image management | Azure Compute Gallery with versioned images | Monthly patching without touching running hosts |

Timeline (indicative, see [`templates/project-plan.csv`](templates/project-plan.csv)):

| Week | Phase |
|---|---|
| 1 | Kick-off, environment review, pilot users, Folder Redirection → KFM pilot |
| 2 | KFM roll-out to all users, golden image build, apps |
| 3 | New host pool, FSLogix, session limits, pilot on Windows 11 |
| 4 | UAT, fixes, production cut-over (assign app groups to all users) |
| 5 | Hypercare, drain and delete the Windows 10 pool |

---

## 4. Deployment / configuration

### Phase 1 — Folder Redirection → OneDrive KFM
Do this **before** the new pool, so users arrive on Windows 11 with their folders already in OneDrive. Full steps: [`docs/folder-redirection-to-onedrive-kfm.md`](docs/folder-redirection-to-onedrive-kfm.md).
1. Back up the redirected folders on the file server.
2. In the existing Folder Redirection GPO, set each folder's **Policy Removal** to *Redirect the folder back to the local user profile location when policy is removed*.
3. Pilot with 1–2 users: remove the GPO from their scope, sign out/in, confirm the data is local.
4. Deploy the OneDrive KFM policies (silently move Windows known folders) and confirm sync.
5. Repeat for everyone, then unlink the Folder Redirection GPO.

### Phase 2 — Golden image and host pool
1. Create a Windows 11 Enterprise multi-session VM from the Marketplace image.
2. Install apps, the management/security agents, Microsoft 365 Apps (shared computer activation) and the **current FSLogix release**.
3. Apply the security baseline, run Windows Update, then generalize:
   ```cmd
   C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown
   ```
4. Capture to an Azure Compute Gallery image version (for example `1.0.0`).
5. Create the new host pool (pooled, breadth-first or depth-first per the client), add session hosts from the gallery image, domain join them to the AVD OU, register them with the host pool.
6. Upgrade VM sizes and move disks to Premium SSD if the review found them undersized.

Monthly patching after go-live: [`docs/golden-image-patching.md`](docs/golden-image-patching.md).

### Phase 3 — FSLogix on the new hosts
1. Create the profile share (or a new folder) on Azure Files with identity-based access. Assign **Storage File Data SMB Share Contributor** to the AVD users group and set the NTFS permissions from Microsoft's FSLogix storage guidance.
2. Configure the profile container, either by GPO (FSLogix ADMX) or on the image:
   ```powershell
   .\scripts\Set-FSLogixProfileConfig.ps1 -VHDLocations '\\stprofiles.file.core.windows.net\profiles-w11' -WhatIf
   .\scripts\Set-FSLogixProfileConfig.ps1 -VHDLocations '\\stprofiles.file.core.windows.net\profiles-w11'
   ```
   The script sets `Enabled=1`, `VHDLocations`, `VolumeType=VHDX`, `DeleteLocalProfileWhenVHDShouldApply=1`, `FlipFlopProfileDirectoryName=1`, shorter retry values, and leaves `PreventLoginWithFailure`/`PreventLoginWithTempProfile` at 0 unless you pass `-BlockFailedLogins`.
3. Make sure there is only **one** source of FSLogix settings (GPO **or** image). Settings in `HKLM\SOFTWARE\Policies\FSLogix` win over `HKLM\SOFTWARE\FSLogix`.

### Phase 4 — Session limits and sign-in
1. GPO → Computer Configuration → Administrative Templates → Windows Components → Remote Desktop Services → Remote Desktop Session Host → **Session Time Limits**: idle and disconnected limits agreed in planning.
2. Host pool → RDP properties: enable SSO if the hosts and identity model support it.
3. If users are asked to sign in to Microsoft 365 apps again during a session, work through [Findings F3](#7-findings--exceptions) before changing FSLogix identity settings.

### Phase 5 — Pilot, UAT and cut-over
1. Assign the Windows 11 desktop app group to the pilot group only.
2. Run the test cases in [`templates/uat-plan.md`](templates/uat-plan.md).
3. Cut-over: assign the app group to all users; set the Windows 10 hosts to **drain mode**.

### Phase 6 — Recover data from old containers (if needed)
If a user's new container misses Desktop shortcuts or files that were never in OneDrive, mount the old container read-only and copy them:
```powershell
# On a host in drain mode, as administrator
.\scripts\Mount-ProfileReadOnly.ps1 -Path '\\stprofiles.file.core.windows.net\profiles\jdoe_S-1-5-21-...\Profile_jdoe.vhdx'
# copy what you need from the drive letter it prints, then:
.\scripts\Mount-ProfileReadOnly.ps1 -Path '<same path>' -Dismount
```

---

## 5. Validation & testing
| Test | Expected |
|---|---|
| Pilot user signs in to the Windows 11 pool | Desktop in under ~60 s; profile on the share (`Get-FSLogixHealth.ps1` shows the VHDX attached) |
| Sign out, sign in on another host | Same settings, Outlook opens without rebuilding the OST |
| Outlook, Teams, OneDrive | Signed in automatically; no repeated prompts during the session |
| Desktop/Documents | Show OneDrive sync status; files present |
| Idle for the agreed time | Session disconnects, then signs out |
| `C:\ProgramData\FSLogix\Logs\Profile` | No `ERROR` lines for the pilot sign-ins |

```powershell
.\scripts\Get-FSLogixHealth.ps1 -ProfileShare '\\stprofiles.file.core.windows.net\profiles-w11' -Last 40
```

---

## 6. Rollback
- **Before cut-over:** nothing changes for users; remove the pilot assignment.
- **After cut-over:** take the Windows 10 hosts out of drain mode and reassign the Windows 10 app group. Because the Windows 11 pool used a **new share**, the old containers are untouched.
- **KFM:** users' folders stay in OneDrive; the KFM policy can be removed without moving data back.

---

## 7. Findings & exceptions
| # | Finding | Impact | Action |
|---|---|---|---|
| F1 | Windows 10 hosts ran FSLogix 3.25.626 while the new Windows 11 hosts had a newer 3.25 build installed directly on the hosts (not in the image) | Profile attach failures, Outlook freezing, sign-in problems | Standardised one current FSLogix release on every host of the pool |
| F2 | After reinstalling FSLogix, most users got a **black screen**. The log showed the VHD attaching, then `Failed to detach vhd(x) (The device is not ready)`, with `PreventLoginWithFailure = 1` | With that setting, any attach/use failure loads the FSLogix shell and blocks the session | Drained hosts, checked SMB access and stale virtual disks, created a **new profile share**; users got new containers and data was copied from the old ones read-only (Phase 6) |
| F3 | Users occasionally had to sign in to Office again; FSLogix Apps/Operational showed Event ID 26 "Import Group policy … key failed (Access is denied)" | Re-authentication prompts | Verify the AAD Broker Plugin package, time sync, host pool SSO, and the FSLogix exclusions before considering `RoamIdentity` (not recommended by Microsoft) |
| F4 | Apps were installed directly on session hosts instead of the image | Every fix had to be repeated per host; image couldn't be rebuilt quickly | Moved apps into the golden image; documented exceptions |
| F5 | Users missed Desktop shortcuts after getting new containers | Support tickets | Read-only mount of the old container and copy back; KFM first prevents this next time |

**Exception:** any app whose installation media isn't available at image build time has to be installed on the hosts afterwards; record it as image debt so the next image includes it.

---

## 8. Lessons learned
1. Put FSLogix in the **image**, one version per pool, and never mix versions between hosts that share containers.
2. Use a **new share** for the new pool. It turns a risky profile change into a reversible one.
3. Move Folder Redirection to OneDrive KFM **before** the rebuild, so user data no longer depends on the profile.
4. `PreventLoginWithFailure = 1` is useful in steady state but hides the real error during a migration; read the FSLogix Profile log first.
5. Plan for the April 2026 Kerberos change: shares hosting FSLogix containers should use AES, not RC4.

## 9. Close-out
- [ ] Windows 10 host pool, VMs, disks and app groups deleted after the hypercare period
- [ ] Old profile share kept read-only for the agreed retention, then deleted
- [ ] Golden image version, FSLogix version and app list recorded
- [ ] Session limit and FSLogix GPOs documented
- [ ] Monthly image patching handed to operations ([`docs/golden-image-patching.md`](docs/golden-image-patching.md))

## Symptoms and error messages this guide helps with

If you searched for one of these, you're in the right place:

- **Azure Virtual Desktop: "We couldn't connect because there are currently no available resources"**: No session host is available: drain mode, max sessions reached, hosts stopped, or agent unhealthy.
- **Users get a temporary profile on AVD with FSLogix**: Share or NTFS permissions, Kerberos to Azure Files, or a locked VHDX.
- **FSLogix "Access is denied" (`0x00000005`) creating the profile container**: The user lacks share-level RBAC or NTFS rights on the profile share.
- **How to move AVD from Windows 10 to Windows 11 multi-session**: Golden image rebuild and side-by-side host pool approach.
- **Folder Redirection to OneDrive Known Folder Move on AVD**: KFM settings and migration order.

## References
**Microsoft Learn: FSLogix**
- [Configure profile containers](https://learn.microsoft.com/fslogix/how-to-configure-profile-containers) · [Configuration setting reference](https://learn.microsoft.com/fslogix/reference-configuration-settings) · [Types of containers](https://learn.microsoft.com/fslogix/concepts-container-types)
- [Install FSLogix](https://learn.microsoft.com/fslogix/how-to-install-fslogix) · [FSLogix release notes](https://learn.microsoft.com/fslogix/overview-release-notes)
- [Configure SMB storage permissions](https://learn.microsoft.com/fslogix/how-to-configure-storage-permissions)
- [Troubleshooting: old, temporary or local profiles](https://learn.microsoft.com/fslogix/troubleshooting-old-temp-local-profiles) · [Container locked or in use](https://learn.microsoft.com/fslogix/troubleshooting-container-locked)

**Microsoft Learn: Azure Virtual Desktop**
- [Deploy Azure Virtual Desktop](https://learn.microsoft.com/azure/virtual-desktop/deploy-azure-virtual-desktop) · [Drain mode](https://learn.microsoft.com/azure/virtual-desktop/drain-mode)
- [Store FSLogix profile containers on Azure Files and AD DS](https://learn.microsoft.com/fslogix/how-to-configure-profile-container-azure-files-active-directory)
- [Configure single sign-on](https://learn.microsoft.com/azure/virtual-desktop/configure-single-sign-on)
- [Azure Compute Gallery](https://learn.microsoft.com/azure/virtual-machines/azure-compute-gallery)

**Microsoft Learn: OneDrive**
- [Redirect Windows known folders to OneDrive](https://learn.microsoft.com/sharepoint/redirect-known-folders) · [Use the sync app on virtual desktops](https://learn.microsoft.com/sharepoint/sync-vdi-support)
