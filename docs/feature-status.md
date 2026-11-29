# Required feature status

This inventory covers the Windows command-line collector, its startup setup and the hosted guide.
The graphical desktop console and the complete release and update workflow are incomplete. The core collection path works on the
current host and the status below describes the current verified scope.

| Area | Current status | Evidence or remaining work |
| --- | --- | --- |
| Recent network usage | Verified on the current host | The collector used the active Wi-Fi profile and returned attributed download and upload bytes. Unattributed bytes retain their own label. |
| Startup and hourly Git history | Verified for registration and immediate launch | The registered shortcut targets the installed collector. Two completed hours produced local commits, including a timed rollover. The clock-boundary and duplicate checks run in `build.bat`. Actual sign-in launch remains unverified. |
| Hourly date-range reports | Verified command-line behavior | Read one committed revision and export per-application totals plus explicit missing hours as JSON or CSV. Desktop report interaction is pending. |
| Collector health | Verified command-line behavior | Read Startup registration, check the installed worker identity and label stale, stopped or unverifiable heartbeats. Desktop health and recovery interaction are pending. |
| Local data and recovery | Partial | History has no remote and the collector separates each completed hour. Settings-driven profile and save-folder changes, safe move and recovery controls are pending. |
| Fresh build and setup | Partial | `build.bat --run` validates and starts the collector. The installed Git path and a pinned portable-package download passed on the current host. A completely fresh-host build remains unverified. |
| Desktop workflows and personalization | Unfinished | A graphical workspace, setup wizard, settings, multilingual and accessible controls, appearance and motion editing, search and command navigation remain open. |
| Built-in utility surfaces | Unfinished | Required file, encoding, JSON, virtual-disk, local model and game-server utilities, capture and export workflows remain open. |
| Installer, update and release delivery | Partial | The unsigned Squirrel.Windows installer, native launcher and bundled Git were built and the launcher ran from its real installed location. Update behavior, complete release automation, an original icon and both portable companions remain open. |
| Hosted guide | Partial | Its public home and source link resolve, its example control works, and the repository homepage points to it. A phone-size PDF covers the current guide and prepared wiki with checked internal navigation. Wiki publication, localization, screenshots and matching visual proofs remain open. |
| Publication checks | Verified for the initial source | A local hook and the hosted publication-language check passed. The default branch requires the hosted check. |
| HTTP API collection | Inapplicable to this product | The checker is local and exposes PowerShell commands and JSON files. It has no HTTP service. |

The collector and visitor guide do not use an account service. Signing in to Windows controls the
local data and startup shortcut. Additional product authentication and setup claims require their
own implemented and verified surfaces.
