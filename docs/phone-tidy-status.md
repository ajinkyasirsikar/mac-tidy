# Show Status on iPhone: the status format

With **Show Status on iPhone** turned on, Mac Tidy announces a few read-only numbers on your local Wi-Fi. **[Phone Tidy](https://github.com/prabhathawale/phone-tidy)**'s "Your Mac" card reads them. This page is the contract between the two apps.

## How it works

- Turning on the switch adds a launch agent, `~/Library/LaunchAgents/local.mactidy.announce.plist`. It runs `Resources/announce-status.sh` at login and keeps it running. Turning the switch off removes the agent.
- The script registers a Bonjour service with `dns-sd -R`. The service name is the Mac's computer name.
- Every 60 seconds it re-reads the numbers. It re-announces only when a rounded version changes (whole GB of free disk, 10% CPU steps, 512 MB memory steps, memory pressure, last clean), and at least every 5 minutes so `updated` stays fresh.
- **Nothing listens on the port.** Bonjour needs a port number, so 47391 is used, but no connection can be made to the Mac and nothing can be sent back. User names, file names and app names are never sent.

## The service

| | |
|---|---|
| Type | `_mactidy._tcp` |
| Domain | `local` |
| Port | `47391` (placeholder; nothing listens on it) |
| Name | the Mac's Computer Name (System Settings › General › About) |

## TXT record, format v1

Each entry is `key=value`, and no value contains spaces.

| Key | Example | Meaning |
|---|---|---|
| `v` | `1` | Format version. Phone Tidy ignores records with a version it doesn't know. |
| `ver` | `1.1` | Mac Tidy version |
| `disk_free_kb` | `112345678` | Free space on the Data volume, in KB |
| `disk_total_kb` | `239362496` | Size of the Data volume, in KB |
| `cpu` | `12` | CPU use across all cores, 0–100 |
| `mem_used_mb` | `5120` | Active + wired + compressed memory, in MB |
| `mem_total_mb` | `8192` | Installed memory, in MB |
| `mem_pressure` | `normal` | `normal`, `warn` or `critical` (from `kern.memorystatus_vm_pressure_level`) |
| `last_clean` | `2026-12-01T21:04:10-0500` | When Mac Tidy last removed something. Empty if never. |
| `last_freed_kb` | `2411724` | How much that clean freed, in KB. Empty if never. |
| `updated` | `2026-12-02T00:15:02-0500` | When these numbers were read |

`last_clean` and `last_freed_kb` come from `~/Library/Application Support/MacTidy/last_run.json`, which Mac Tidy writes after each run that frees space:

```json
{"date":"2026-12-01T21:04:10-0500","freed_kb":2411724}
```

## Try it

Print the record once without announcing anything:

```bash
"/Applications/Mac Tidy.app/Contents/Resources/announce-status.sh" --print
```

See what's on the network (press Ctrl-C to stop):

```bash
dns-sd -B _mactidy._tcp
dns-sd -L "<Computer Name>" _mactidy._tcp
```

## Privacy

Anyone on the same Wi-Fi can see these numbers and the Mac's name. That's why the switch is off by default, and why the user guide suggests turning it off on public networks. On the iPhone, Phone Tidy only browses once you tap **Show My Mac**, and iOS asks for Local Network permission.
