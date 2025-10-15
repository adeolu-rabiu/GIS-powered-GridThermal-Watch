# 🧭 Expanding Root Disk to Use Full 240GB on Ubuntu (LVM)

This guide assumes:
- You installed Ubuntu using LVM (Logical Volume Manager).
- Your root volume is currently **~100 GB** and you want to expand it to use the **full disk** (e.g., 240 GB).
- The root filesystem is `/dev/mapper/ubuntu--vg-ubuntu--lv`.

---

## 🪜 Step 1: Check Current Disk and Volume Setup

```bash
lsblk
df -h
sudo vgs
sudo lvs
sudo pvs
✅ Verify which disk (/dev/sda) has unallocated space.

🪜 Step 2: Grow the Physical Disk (if needed)
If you’re using a virtual machine:

In VirtualBox or your hypervisor, increase the virtual disk size to 240 GB.

Then rescan the disk inside Ubuntu:

bash
Copy code
sudo growpart /dev/sda 3
# or, if growpart isn't available
sudo partprobe /dev/sda
(Replace 3 with your root partition number — check with lsblk.)

🪜 Step 3: Resize the Partition
Check partitions:

bash
Copy code
sudo fdisk -l
Grow the partition containing the LVM PV (likely /dev/sda3):

bash
Copy code
sudo growpart /dev/sda 3
Recheck:

bash
Copy code
lsblk
�� Step 4: Extend the Physical Volume (PV)
bash
Copy code
sudo pvresize /dev/sda3
sudo pvs
You should now see the extra space available in your PV.

🪜 Step 5: Extend the Logical Volume (LV)
bash
Copy code
sudo lvextend -l +100%FREE /dev/mapper/ubuntu--vg-ubuntu--lv
sudo lvs
This tells LVM to use all remaining free space.

🪜 Step 6: Resize the Filesystem
For ext4 (most common):

bash
Copy code
sudo resize2fs /dev/mapper/ubuntu--vg-ubuntu--lv
For XFS (if used):

bash
Copy code
sudo xfs_growfs /
�� Step 7: Verify the New Size
bash
Copy code
df -h
lsblk
✅ Your root filesystem should now show ~240 GB.

🪜 Optional: Clean Up and Optimize
bash
Copy code
sudo apt autoremove -y
sudo apt clean
sudo journalctl --vacuum-time=7d
This removes unnecessary packages and old logs to keep your disk clean.

📝 Notes
If growpart is not installed:

bash
Copy code
sudo apt update
sudo apt install cloud-guest-utils
If your partitioning is different, adjust /dev/sda3 and /dev/mapper/ubuntu--vg-ubuntu--lv accordingly.

Always back up before making disk changes on production systems.

✅ After completion
Your / mount point should show:

swift
Copy code
Filesystem                         Size  Used Avail Use% Mounted on
/dev/mapper/ubuntu--vg-ubuntu--lv  240G   6.6G  220G   3% /
