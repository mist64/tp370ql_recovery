# drivers/ — third-party NovaGo drivers (not written by this project)

Every driver folder here is an **unmodified copy** from
[jakibaki/novago-driver-dump](https://github.com/jakibaki/novago-driver-dump) at commit
`c8205ba28b28717b28c19faa813e480f46b7c1d9` (`drivers/`). That repo holds the `Export-WindowsDriver`
output of a real ASUS NovaGo TP370QL. The drivers are by Qualcomm, ASUS and others. They are kept
here so the build still works if that repo disappears.

These 7 upstream folders are left out on purpose:

| Folder | Why it's left out |
|---|---|
| `tp370ql_261.inf_arm64_476271e9bdd2ba70` | BIOS 261 firmware capsule: installing it would flash the firmware |
| `prnms001.inf_arm64_*` (2), `prnms009.inf_arm64_*` (2) | Microsoft print drivers that are already in Windows |
| `qcdx8998.inf_arm64_87dea5cc2b60567a` | GPU driver 22.18.1073 (11/2017), superseded by `qcdx8998.inf_arm64_1e5e1a0b4b1d523e` (22.18.1078, 06/2018) |
| `qcsubsys8998.inf_arm64_ea947e8a64f3de11` | Subsystem driver 2.0.1073.4 (11/2017), superseded by `qcsubsys8998.inf_arm64_5987df230cbff19e` (2.0.1078.1, 06/2018) |

To check this folder against upstream:

```sh
git clone https://github.com/jakibaki/novago-driver-dump
git -C novago-driver-dump checkout c8205ba28b28717b28c19faa813e480f46b7c1d9
diff -r novago-driver-dump/drivers drivers
```

The diff should list only the 7 folders above (as `Only in novago-driver-dump/drivers`) and this README.

`novago-usb.sh` refuses to build if any file here changes. It checks a SHA-256 over all files
in the driver folders (`DRV_TREE_SHA256`).
