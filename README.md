# Boilerstatus

Toon app with two tiles:

- **Ketel status**: room setpoint and temperature, boiler setpoint, flow ("Uit") and return ("In") temperature, water pressure and burner modulation. Tap the tile to choose what the dimmed tile shows: water pressure or modulation level.
- **Boiler Minutes**: how many minutes the burner has been on today. Only useful for on/off controlled boilers. The Toon logs this counter once an hour, so the value can be up to an hour behind.

A value that has not been received is shown as `-`. When no valid value has come in for 10 minutes, the values on the tile are dimmed.

## Data source

Every minute the app reads the `hcb_rrd` loggers on the Toon itself (`thermstat_realTemps`, `thermstat_setpoint`, `thermstat_boilerSetpoint`, `thermstat_boilerTemp`, `thermstat_boilerRetTemp`, `thermstat_boilerChPressure`) and `happ_thermstat?action=getThermostatInfo` for the modulation level. The burner minutes come from `boiler_burner_minutes` every 5 minutes.

Newer `happ_thermstat` builds no longer log `thermstat_boilerTemp` and `thermstat_boilerRetTemp`; the Toon then answers `unknown logger` and the tile shows `-` for flow and return temperature. On a rooted Toon these loggers can be restored with a separate `happ_thermstat` patch. That patch is not part of this app.

## boilervalues.txt

After each refresh the app writes `/var/volatile/tmp/boilervalues.txt` (tmpfs, empty after a restart until the first refresh), for use by other systems such as Domoticz:

```json
{
  "sampleTime": "start of the query window",
  "measuredTime": "time stamp of the most recent sample",
  "boilerSetpoint": 55.0,
  "roomTempSetpoint": 20.5,
  "boilerPressure": 1.7,
  "roomTemp": 20.3,
  "boilerOutTemp": 56.0,
  "boilerInTemp": 40.5,
  "boilerModulationLevel": 37,
  "dataStale": false
}
```

A value that has not been received is `null`. `dataStale` is `true` when no valid sample has been received for 10 minutes.

## Settings

The dim state choice is stored in `/mnt/data/tsc/boilerstatus.userSettings.json`. The file of older versions (`showPressureInDimState.txt` in the app folder) is read once when the new file does not exist yet.

## Tests

The scheduling and parsing logic can be tested outside the Toon with Node.js:

```sh
node tests/run_tests.js
```

The translations are in `lang/*.ts`; build the `.qm` files with `lrelease lang/*.ts`.
