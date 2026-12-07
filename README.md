# Hunt Face

Hunt Face is a Connect IQ watch face for the Garmin Forerunner 265, designed from `garmin_concept.png`.

## Data shown

- Local time, date, sunrise, and sunset.
- Daily steps and calories, with progress lines (10,000-step and 1,000-kcal goals).
- A proportional watch battery bar.
- Heart rate and estimated time to recovery from Garmin activity data.
- Wind direction from Open-Meteo, refreshed no more often than every 30 minutes.
- Time remaining until 30 minutes before sunrise and 30 minutes after sunset.

The watch face uses Garmin's most recently available GPS position because Connect IQ watch faces cannot start GPS themselves. The coordinates and latest wind direction are saved on the watch; coordinates are sent to Open-Meteo for wind direction, with refreshes limited to once every 30 minutes. If the watch has no available position yet, sunrise/sunset and wind show placeholders until a position is available. Polar days or nights without a sunrise or sunset also show placeholders.

## Build and test

Open this folder in Garmin's Connect IQ extension for Visual Studio Code and build for `fr265`, or use the installed Connect IQ SDK to create a simulator/device build:

```powershell
monkeyc -f monkey.jungle -d fr265 -o bin\HuntFace.prg -y "$env:APPDATA\Garmin\ConnectIQ\developer_key"
```

Install the resulting program with the Connect IQ simulator or Garmin Express.

## Publish to the Connect IQ Store

The project currently supports the Forerunner 265 only. To create a signed Store package, install the Connect IQ SDK and a Java runtime supported by that SDK, and keep your Garmin developer key private and outside the repository. The build script uses the SDK selected in `current-sdk.cfg` and the default key at `%APPDATA%\Garmin\ConnectIQ\developer_key`:

```powershell
.\scripts\build-store.ps1
```

If needed, pass explicit paths with `-SdkPath` and `-DeveloperKey`. The script creates `bin\HuntFace.iq`, a release Store package for the products listed in `manifest.xml`. Create a developer account, upload the package through the [Garmin Developer Portal](https://apps.garmin.com/en-US/developer/upload), and complete the listing details, screenshots, and review submission. Review Garmin's [app review guidelines](https://developer.garmin.com/connect-iq/app-review-guidelines/) before submitting.
