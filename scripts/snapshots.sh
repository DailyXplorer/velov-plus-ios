#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/snapshots"
APP="$DERIVED/Build/Products/Debug-iphonesimulator/VelovCompagnon.app"
BUNDLE=io.github.dailyxplorer.velov
mkdir -p "$OUT"

RUNTIME=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS" and x["isAvailable"]]; print(r[-1]["identifier"] if r else "")')
[[ -n "$RUNTIME" ]] || { echo "no iOS simulator runtime installed"; exit 1; }
UDID=$(xcrun simctl list devices -j | python3 -c "import json,sys; d=[x['udid'] for v in json.load(sys.stdin)['devices'].values() for x in v if x['name']=='$SIM_NAME' and x['isAvailable']]; print(d[0] if d else '')")
[[ -n "$UDID" ]] || UDID=$(xcrun simctl create "$SIM_NAME" "$SIM_TYPE" "$RUNTIME")
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl ui "$UDID" appearance light
xcrun simctl install "$UDID" "$APP"

shot() {
  local screen=$1 file=$2 wait=${3:-5}
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE" -VelovSample YES -VelovScreen "$screen" >/dev/null
  sleep "$wait"
  xcrun simctl io "$UDID" screenshot --type=png "$OUT/$file.png" >/dev/null 2>&1
  echo "snapshots/$file.png"
}

shot overview 01-overview 7
shot overviewMap 01b-overview-map 8
shot noSubscription 01c-no-subscription 7
shot trips 02-trips
shot tripsUnknown 02b-trips-unknown
shot tripSheet 03-trip-sheet 6
shot stations 04a-stations 8
shot stationSheet 04-stations-sheet 9
shot stationSheetLong 04b-stations-sheet-long 9
shot bikeList 05-bike-list 9
shot bikeAvoidList 05b-bike-list-avoid 9
shot bikeSheet 06-bike-sheet 10
shot bikeAvoid 06b-bike-avoid 10
shot points 07-points
shot account 08-account
shot accountEnd 08b-account-end 7
shot bookingBanner 09-booking-banner 6
shot bookingStations 09b-booking-stations 9
shot bookingExpired 09c-booking-expired 6
shot liveActivityLock 10-live-activity-lock 5
shot liveActivityIsland 11-live-activity-island 5
shot tripActivityLock 10b-trip-activity-lock 5
shot tripActivityIsland 11b-trip-activity-island 5
shot bookConfirm 12a-book-confirm 12
shot bookRefused 12b-book-refused 12
shot bookUncertain 12c-book-uncertain 12
shot unlockConfirm 12-unlock-confirm 7
shot unlockUncertain 13-unlock-uncertain 9
shot unlockReleased 13b-unlock-released 7
shot unlockRefused 13c-unlock-refused 7
shot secondCode 13d-second-code 7
shot secondPoints 13e-second-points 7
shot secondReady 13f-second-ready 7
shot secondShort 13g-second-short 7
shot secondHeld 13h-second-held 8
shot secondUnsure 13i-second-unsure 8
shot secondRefused 13j-second-refused 8
shot secondFailed 13k-second-failed 7
shot secondMaxed 13l-second-maxed 9
shot rateCard 14-rate-card 6
shot accountEdit 15-account-edit 6
shot tripEnded 17-trip-ended 6
shot tripEndedStars 18-trip-ended-stars 6
shot stats 16a-stats 8
shot statsCharts 16b-stats-charts 9
shot statsTipFirst 16g-stats-tooltip-first 9
shot statsTipMiddle 16k-stats-tooltip-middle 9
shot statsTipLast 16h-stats-tooltip-last 9
shot statsHeatmap 16c-stats-heatmap 9
shot statsHeatTip 16i-stats-heatmap-tooltip 9
shot statsDonut 16j-stats-donut 9
shot statsRecords 16d-stats-records 9
shot statsBike 16f-stats-bike-sheet 12
shot statsEnd 16e-stats-end 9
shot ongoingBanner 19-ongoing-banner 7
shot secondBanners 19b-second-banners 7
shot ongoingTrips 19c-ongoing-trips 7
shot bikePage 20-bike-page 9
shot profilePage 21-profile-page 7
shot contactPage 22-contact-page 7
shot journalPage 23-journal-page 7
shot toggleDialog 24-toggle-dialog 8
shot logoutDialog 25-logout-dialog 7
shot choiceSheet 26-choice-sheet 9
shot viaPick 27-via-pick 8
shot viaChoices 27b-via-choices 10
shot viaChosen 27c-via-chosen 9
shot viaReview 28-via-review 9
shot viaUncertain 29-via-uncertain 10
shot inviteDialog 30-invite-dialog 8
shot inviteCode 31-invite-code 9
shot renewalToggle 32-renewal-toggle 7
shot renewalDialog 33-renewal-dialog 8
shot contactUncertain 34-contact-uncertain 9
shot stationsSearch 35-stations-search 8
shot stationsStands 35b-stations-stands 9
shot stationsElectrical 35c-stations-electrical 9
shot stationsUnknown 35d-stations-unknown 8
shot stationsEmptyFilter 36-stations-empty-filter 8
shot locationError 37-location-error 8
shot locationTimeout 37b-location-timeout 8
shot pageFailure 38-page-failure 10
shot tripsFailure 38b-trips-failure 6
shot accountFailureStations 38c-account-failure-stations 10
shot accountFailureBike 38d-account-failure-bike 11
shot bikeListFailure 39-bike-list-failure 9
shot bikeOwnBooking 40-bike-own-booking 10
shot bigBalance 41-overview-big-balance 7
shot dockWhileBikes 42-dock-while-bikes 13
shot login 43-login 5
shot loginError 43b-login-error 5
shot guestStations 44-guest-stations 8
shot guestStationSheet 45-guest-station-sheet 9
shot guestBikeSheet 46-guest-bike-sheet 10
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
