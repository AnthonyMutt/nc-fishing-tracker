# Building the NC Fishing Tracker mobile apps

The website (this repo, served by Vercel at fihtracker.com) is wrapped into
native **iOS** and **Android** apps with [Capacitor](https://capacitorjs.com).
The same `index.html` powers the website and both apps.

- **App ID:** `com.anthonymutt.fihtracker`
- **App name:** NC Fishing Tracker
- The app bundles the front end and fetches Supabase config from
  `https://fihtracker.com/api/config` at launch (see `index.html` +
  the CORS header in `api/config.js`), so **the website must stay deployed**.

---

## Everyday workflow

After editing `index.html`, refresh the native projects:

```bash
npm install          # first time only
npm run sync         # copies index.html -> www/ and runs `cap sync`
```

Then open the platform you want:

```bash
npm run open:android   # opens Android Studio
npm run open:ios       # opens Xcode (Mac only)
```

---

## Android (works on Windows or Mac)

1. Install [Android Studio](https://developer.android.com/studio) (free).
2. `npm run open:android` → let Gradle finish syncing.
3. Press **Run ▶** to launch on an emulator or a plugged-in phone.
4. To publish: **Build → Generate Signed Bundle / APK → Android App Bundle (.aab)**,
   create a keystore (keep it safe — you need it for every future update), and
   upload the `.aab` to the [Google Play Console](https://play.google.com/console)
   ($25 one-time).

## iOS (Mac required)

1. On your Mac: install **Xcode** (App Store) and **CocoaPods** (`sudo gem install cocoapods`).
2. Clone this repo, then:
   ```bash
   npm install
   npm run build:app
   npx cap add ios        # generates the ios/ project (Mac only)
   npx cap open ios       # opens Xcode
   ```
3. In Xcode: set your **Team** (needs a paid [Apple Developer](https://developer.apple.com/programs/) account, $99/yr), pick a device/simulator, press **Run ▶**.
4. To publish: **Product → Archive → Distribute App → App Store Connect**, then
   submit for review in [App Store Connect](https://appstoreconnect.apple.com).

---

## App icons & splash screens

Before submitting, replace the default Capacitor icon:

1. Put a **1024×1024** `icon.png` (and optional `splash.png` 2732×2732) in an
   `assets/` folder.
2. Generate every size automatically:
   ```bash
   npm install -D @capacitor/assets
   npx capacitor-assets generate
   ```

## Store submission checklist

- [ ] App icon (1024×1024) + splash
- [ ] Screenshots (a few per device size — take from the simulator)
- [ ] Short + full description, keywords, support URL (fihtracker.com), privacy policy URL
- [ ] Apple: complete App Privacy questions (you collect email + fishing data via Supabase)
- [ ] Apple review note: this is a full app with accounts/data, not a plain web view

## Apple rejection risk (important)

Apple guideline **4.2** rejects apps that are "just a website." To be safe, keep
adding native value — e.g., push notifications, offline support, or a native
share sheet via Capacitor plugins. The account system + live data already help.
