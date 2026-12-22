// Shows policy alarms while the app is closed or in the background, and
// opens the app when one is tapped. Firebase Messaging registers this file.
// Keep the version in step with supportedFirebaseJsSdkVersion in the
// firebase_core_web package (13.3.0 for firebase_core_web 4.2.0).
importScripts("https://www.gstatic.com/firebasejs/13.3.0/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/13.3.0/firebase-messaging-compat.js");

// The same public web settings as lib/firebase_options.dart.
firebase.initializeApp({
  apiKey: "AIzaSyDdg-dto2f89Y3cwtOGAm2k1jk7FR6EiX4",
  authDomain: "ospyoung-68f3e.firebaseapp.com",
  projectId: "ospyoung-68f3e",
  storageBucket: "ospyoung-68f3e.firebasestorage.app",
  messagingSenderId: "561892698299",
  appId: "1:561892698299:web:89319b9fc40662869ba19e",
});

// Alarms carry a notification part, which the SDK shows by itself; a tap
// opens the link the server set (the app's address).
firebase.messaging();
