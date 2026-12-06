# zk_web_demo

Flutter Web reference app for the ZK Fingerprint Agent: enroll admins, approve a refund with
an admin's finger, and a raw capture. Start the agent first, then:

```powershell
flutter run -d chrome --web-port 5000
```

`lib/fingerprint/fingerprint_dialog.dart` and `lib/admin/admin_approval.dart` are the two files
meant to be copied into a real app.
