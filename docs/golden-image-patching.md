# Monthly golden image patching (Azure Compute Gallery)

Run after Patch Tuesday. Session hosts are replaced from the new image version; they are not patched in place.

1. **Create a build VM from the latest image version** in the gallery (same size family as the hosts). Don't domain join it.
2. **Patch it.** Windows Update (or the cumulative update `.msu`), Microsoft 365 Apps update, FSLogix if a new release is approved, agents. Reboot until no updates remain.
3. **Clean up and generalize:**
   ```cmd
   C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown
   ```
   Wait until the VM shows **Stopped (deallocated)**.
4. **Capture** → *Yes, share it to a gallery as a VM image version* → same image definition, next version (`1.0.1`). Tick *Delete this VM after creating the image* if you don't keep build VMs.
5. **Test:** add one session host from the new version to a validation host pool (or the main pool in drain mode), sign in with a test user, run the UAT smoke tests.
6. **Roll out:** add new hosts from the new version, put old hosts in drain mode, remove them once empty.
7. **Record** the version number, KB numbers and FSLogix version in the change log.

Tips
- Keep the previous two image versions for rollback; mark older ones *Exclude from latest*.
- If sysprep fails on Appx packages, remove the package for all users before generalizing (`Get-AppxPackage -AllUsers <name> | Remove-AppxPackage -AllUsers`).

References
- [Azure Compute Gallery](https://learn.microsoft.com/azure/virtual-machines/azure-compute-gallery)
- [Prepare a Windows image for Azure Virtual Desktop](https://learn.microsoft.com/azure/virtual-desktop/set-up-customize-master-image)
- [Drain mode](https://learn.microsoft.com/azure/virtual-desktop/drain-mode)
