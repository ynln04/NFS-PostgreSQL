WORKSTATION FENCING — LAB PROTOTYPE, NOT A VENDOR-CERTIFIED AGENT

Assumption: VMware Workstation runs on a Windows host. If it runs on Linux,
do not use the PowerShell controller; adapt and retest the controller first.

The Python agent calls the Windows host over SSH. The host uses vmrun -T ws
stop <allowlisted-vmx> hard, then checks BOTH vmrun list and vmware-vmx.exe
process visibility. Unknown status, SSH failure, missing VMX or inaccessible
process command lines cause failure, never a successful fence acknowledgement.

The host-side script must run as the same Windows account that owns/runs the
two VMs, with permission to inspect all VMware processes. The package refuses
operation until ExpectedIdentity and OwnerAndVisibilityVerified are configured.
This is still not proof of correct fencing: test actual power-off in both
directions, wrong credentials, an unknown VM, an inaccessible host and an SSH
session with limited process visibility BEFORE enabling workload resources.

Use a dedicated SSH key per Linux node, verified host keys, and restrict inbound
SSH to the two node IPs. Prefer a forced command / constrained endpoint exposing
only Invoke-NfsVmPower.ps1. A general SSH login as the VM owner grants substantial
Windows-host access; acceptable only in an isolated disposable lab until the
endpoint is constrained. Do not store passwords in this package.

No vCenter credentials are needed. fence_vmware_soap/rest must not be substituted
as if Workstation were a vCenter/ESXi API endpoint.

Two VMs on one physical Workstation host do not survive failure of that host.
If this controller cannot prove power-off reliably, leave workload activation
blocked. Do not disable STONITH, fabricate successful responses, or promote DRBD
manually after an unconfirmed failure.
