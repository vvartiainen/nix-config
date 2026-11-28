# Disk cleanup

Removes large rebuildable data: sandbox home disks, builder VM disks and
Xcode caches. Each item comes back on its next use. Check sizes first and
skip what you still need:

```sh
df -h /System/Volumes/Data
du -sh ~/.agent-sandbox/state/*/home.img ~/Library/Developer/Xcode/*
sudo du -sh /var/lib/linux-builder/nixos.qcow2 \
  /var/lib/rosetta-builder/.lima/rosetta-builder-vm
```

## Agent sandbox home disks

Stop the sandbox VMs first (`pgrep -fl vfkit` prints nothing). Deleting a
home disk loses everything in that sandbox's home directory.

```sh
command rm ~/.agent-sandbox/state/*/home.img
```

## Builder disks

Both builders recreate their disks when missing: linux-builder on its next
start (`just builder-start`), rosetta-builder on the next Linux build,
with new SSH keys. Keep `/var/lib/linux-builder/keys`. The first builds
afterwards are slower. The disks grow back to the `diskSize` set in
[linux-builder.nix](../../nix/modules/darwin/linux-builder.nix) and
[rosetta-builder.nix](../../nix/modules/darwin/rosetta-builder.nix).

```sh
sudo launchctl bootout system/org.nixos.linux-builder
sudo launchctl bootout system/org.nixos.rosetta-builderd
sudo rm /var/lib/linux-builder/nixos.qcow2
sudo rm -rf /var/lib/rosetta-builder/.lima/rosetta-builder-vm
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.linux-builder.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.rosetta-builderd.plist
```

`bootout` fails harmlessly for a daemon that is not loaded.

## Xcode

Close Xcode first. Xcode copies device support again when you next debug on
a physical device. DerivedData holds build caches, so the next build of
each project is a clean build. Keep simulators you use; list them with
`xcrun simctl list devices` and `xcrun simctl runtime list`.

```sh
command rm -rf ~/Library/Developer/Xcode/"iOS DeviceSupport"/*
command rm -rf ~/Library/Developer/Xcode/DerivedData
```

## Local snapshots

Local Time Machine snapshots keep deleted data allocated, so `df` barely
changes until they are gone. Run a backup to take a fresh snapshot, then
delete all but the newest one:

```sh
tmutil startbackup --block
tmutil listlocalsnapshotdates / | tail -n +2 | sed '$d' |
  while read -r date; do sudo tmutil deletelocalsnapshots "$date"; done
tmutil listlocalsnapshots /
df -h /System/Volumes/Data
```

`listlocalsnapshots` should list one snapshot.
