# Required feature status

This inventory covers the Windows command-line collector, its startup setup and the hosted guide.
The release packages and a desktop console are incomplete. The core collection path works on the
current host and the status below describes the current verified scope.

| Area | Current status | Evidence or remaining work |
| --- | --- | --- |
| Recent network usage | Verified on the current host | The collector used the active Wi-Fi profile and returned attributed download and upload bytes. Unattributed bytes retain their own label. |
| Startup and hourly Git history | Verified for registration and immediate launch | The registered shortcut targets the installed collector. The first completed hour produced one local commit; the clock-boundary and duplicate checks run in `build.bat`. Actual sign-in launch remains unverified. |
| Local data and recovery | Partial | History has no remote and the collector separates each completed hour. Settings-driven profile and save-folder changes, safe move and recovery controls are pending. |
| Fresh build and setup | Partial | `build.bat --run` validates and starts the collector. The installed Git route passed. Cold acquisition on a fresh host and the packaged installer are pending. |
| Desktop workflows and personalization | Unfinished | A graphical workspace, setup wizard, settings, multilingual and accessible controls, appearance and motion editing, search and command navigation remain open. |
| Built-in utility surfaces | Unfinished | Required file, encoding, JSON, virtual-disk, local model and game-server utilities, capture and export workflows remain open. |
| Installer, update and release delivery | Unfinished | A genuine Squirrel.Windows release, update verification, original icon and portable build and documentation companions remain open. |
| Hosted guide | Partial | Its public home and source link resolve, its example control works, and the repository homepage points to it. Full article and wiki parity, localization, phone PDF, screenshots and matching visual proofs remain open. |
| Publication checks | Verified for the initial source | A local hook and the hosted publication-language check passed. The default branch requires the hosted check. |
| HTTP API collection | Inapplicable to this product | The checker is local and exposes PowerShell commands and JSON files. It has no HTTP service. |

The collector and visitor guide do not use an account service. Signing in to Windows controls the
local data and startup shortcut. Additional product authentication and setup claims require their
own implemented and verified surfaces.
