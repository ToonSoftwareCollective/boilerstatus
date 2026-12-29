import QtQuick 2.1
import qb.components 1.0
import qb.base 1.0

/*
 * BoilerstatusApp.qml
 *
 * Toon application for boiler parameters display.
 * data is retrieved from the rra databases (used to be happ_thermstat)
 *
 * 20170117: marcelr, first draft
 * 20180118: Toonz, rewritten to use rra database as datasource
 */

App {
    id: boilerStatusApp


    property url tileUrl : "BoilerstatusTile.qml"
    property url tile2Url : "BoilerstatusTileMinutes.qml"
    property url thumbnailIcon: "qrc:/tsc/boilerstatus.png"

    /* boiler status parameters, NaN until a valid value has been received */

    property real boilerSetpoint: NaN
    property real roomTempSetpoint: NaN
    property real boilerPressure: NaN
    property real roomTemp: NaN
    property real boilerOutTemp: NaN
    property real boilerInTemp: NaN
    property real boilerModulationLevel: NaN
    property real boilerBurnerMinutesNow: NaN
    property real boilerBurnerMinutesDayStart: NaN
    property real boilerBurnerMinutesToday: (isNaN(boilerBurnerMinutesNow) || isNaN(boilerBurnerMinutesDayStart)) ? NaN : Math.max(0, boilerBurnerMinutesNow - boilerBurnerMinutesDayStart)
    property bool showPressureInDimState : true
    property string sampleTime		// start of the query window ("now - 5 minutes"), kept for compatibility
    property string measuredTime	// time stamp of the most recent valid sample from hcb_rrd

    /* freshness of the data shown on the tile */
    property double lastValidSampleMs: 0
    property bool dataStale: true
    property int staleAfterMs: 600000	// 10 minutes without a valid sample

    /* requests that are still running, per group, so a hanging request is aborted on the next round */
    property var activeRequests: ({ "values": [], "minutes": [] })
    property int valuesRound: 0

    property string ipToon : "127.0.0.1"  //can put any external Toon ip address as well for testing purposes

    property string settingsFile: "file:///mnt/data/tsc/boilerstatus.userSettings.json"
    property string legacySettingsFile: "file:///HCBv2/qml/apps/boilerstatus/showPressureInDimState.txt"
    property string boilerValuesFile: "file:///var/volatile/tmp/boilervalues.txt"

    function init() {
	registry.registerWidget( "tile", tileUrl, this, null,
				 { thumbLabel: qsTr("Ketel status"),
				   thumbIcon: thumbnailIcon,
				   thumbCategory: "general",
				   thumbWeight: 30,
				   baseTileWeight: 10,
				   thumbIconVAlignment: "center" } );
	registry.registerWidget( "tile", tile2Url, this, null,
				 { thumbLabel: qsTr("Boiler Minutes"),
				   thumbIcon: thumbnailIcon,
				   thumbCategory: "general",
				   thumbWeight: 30,
				   baseTileWeight: 10,
				   thumbIconVAlignment: "center" } );
	}

	Component.onCompleted: {

 		datetimeTimer.start();
		boilerMinutesTimer.start();
		readDefaults();
	}

	/* "-" for a value that has not been received (yet), otherwise the localized number */
	function formatValue(value, decimals) {
		if (isNaN(value)) {
			return "-";
		}
		return i18n.number(Number(value), decimals);
	}

	function parseJson(text) {
		try {
			return JSON.parse(text);
		} catch (e) {
			console.log("Boilerstatus: invalid JSON received: " + e);
			return null;
		}
	}

	function readDefaults() {
		var doc = new XMLHttpRequest();
		doc.onreadystatechange = function() {
			if (doc.readyState == XMLHttpRequest.DONE) {
				var settings = (doc.responseText.length > 0) ? parseJson(doc.responseText) : null;
				if (settings && typeof settings.showPressureInDimState === "boolean") {
					showPressureInDimState = settings.showPressureInDimState;
				} else {
					readLegacyDefaults();
				}
			}
		}
		doc.open("GET", settingsFile, true);
		doc.send();
	}

	/* settings file of version 1.0.9 and older, only read when the new file does not exist yet */
	function readLegacyDefaults() {
		var doc4 = new XMLHttpRequest();
		doc4.onreadystatechange = function() {
			if (doc4.readyState == XMLHttpRequest.DONE) {
				if (doc4.responseText.length > 2) {
					showPressureInDimState = (doc4.responseText == "true");
				}
			}
		}
		doc4.open("GET", legacySettingsFile, true);
		doc4.send();
	}

	function saveShowPressureInDimState() {
   		var doc2 = new XMLHttpRequest();
		doc2.open("PUT", settingsFile);
		doc2.send(JSON.stringify({ "showPressureInDimState": showPressureInDimState }));
	}

	/* the most recent sample in an hcb_rrd answer that holds a number, or null */
	function lastValidSample(infoJson) {
		var result = null;
		if (infoJson === null || typeof infoJson !== "object") {
			return result;
		}
		for (var props in infoJson) {
			var raw = infoJson[props];
			if (raw === null) {
				continue;
			}
			var value = parseFloat(raw);
			if (!isNaN(value)) {
				result = { "time": props, "value": value };
			}
		}
		return result;
	}

	function abortRequests(group) {
		var list = activeRequests[group];
		activeRequests[group] = [];
		for (var i = 0; i < list.length; i++) {
			list[i].abort();
		}
	}

	function forgetRequest(group, xhr) {
		var list = activeRequests[group];
		var index = list.indexOf(xhr);
		if (index >= 0) {
			list.splice(index, 1);
		}
	}

	/* GET url, then call handler(json) with the parsed answer or null on any failure */
	function startRequest(group, url, handler) {
		var xhr = new XMLHttpRequest();
		xhr.onreadystatechange = function() {
			if (xhr.readyState == XMLHttpRequest.DONE) {
				forgetRequest(group, xhr);
				if (xhr.status == 200) {
					handler(parseJson(xhr.responseText));
				} else {
					handler(null);
				}
			}
		}
		activeRequests[group].push(xhr);
		xhr.open("GET", url, true);
		xhr.send();
	}

	/* the Toon logs 0 for a temperature the boiler does not report: treat it as "no value" */
	function boilerTempOrNaN(value) {
		return value > 0 ? value : NaN;
	}

	function setBoilerParameter(variableName, value) {
		switch(variableName) {
			case "boilerSetpoint":
				boilerSetpoint = value;
				break;
			case "roomTempSetpoint":
				roomTempSetpoint = value;
				break;
			case "boilerPressure":
				boilerPressure = value;
				break;
			case "roomTemp":
				roomTemp = value;
				break;
			case "boilerOutTemp":
				boilerOutTemp = boilerTempOrNaN(value);
				break;
			case "boilerInTemp":
				boilerInTemp = boilerTempOrNaN(value);
				break;
			case "boilerBurnerMinutesNow":
				boilerBurnerMinutesNow = value;
				break;
			case "boilerBurnerMinutesDayStart":
				boilerBurnerMinutesDayStart = value;
				break;
			default:
				break;
		}
	}

	/*
	 * Read one hcb_rrd logger. Only a valid sample updates the value: an empty answer, a
	 * null (NaN) sample or a failed request keeps the previous value. onDone(sample) is
	 * always called, with the sample or null.
	 */
	function getBoilerParameter(group, loggerName, variableName, rradatabase, fromToStr, onDone) {
		var url = "http://" + ipToon + "/hcb_rrd?action=getRrdData&loggerName=" + loggerName + "&" + rradatabase + "&readableTime=1&nullForNaN=1&from=" + fromToStr;
		startRequest(group, url, function(infoJson) {
			var sample = lastValidSample(infoJson);
			if (sample !== null) {
				setBoilerParameter(variableName, sample.value);
			}
			if (onDone) {
				onDone(sample);
			}
		});
	}

	function getThermostatInfo(onDone) {
		startRequest("values", "http://" + ipToon + "/happ_thermstat?action=getThermostatInfo", function(infoJson) {
			if (infoJson !== null && typeof infoJson === "object") {
				var level = parseFloat(infoJson["currentModulationLevel"]);
				if (!isNaN(level)) {
					boilerModulationLevel = level;
				}
			}
			onDone();
		});
	}

	function hasAnyValue() {
		return !isNaN(boilerSetpoint) || !isNaN(roomTempSetpoint) || !isNaN(boilerPressure) || !isNaN(roomTemp) ||
		       !isNaN(boilerOutTemp) || !isNaN(boilerInTemp) || !isNaN(boilerModulationLevel);
	}

	function updateStale() {
		dataStale = (lastValidSampleMs === 0) || ((new Date().getTime() - lastValidSampleMs) > staleAfterMs);
	}

	/* NaN is written as null, so a reader can tell "no value" from 0 */
	function jsonValue(value) {
		return isNaN(value) ? null : value;
	}

	function writeBoilerValues() {
		var infoJSson = {};
		infoJSson["sampleTime"] = sampleTime;
		infoJSson["measuredTime"] = measuredTime;
		infoJSson["boilerSetpoint"] = jsonValue(boilerSetpoint);
		infoJSson["roomTempSetpoint"] = jsonValue(roomTempSetpoint);
		infoJSson["boilerPressure"] = jsonValue(boilerPressure);
		infoJSson["roomTemp"] = jsonValue(roomTemp);
		infoJSson["boilerOutTemp"] = jsonValue(boilerOutTemp);
		infoJSson["boilerInTemp"] = jsonValue(boilerInTemp);
		infoJSson["boilerModulationLevel"] = jsonValue(boilerModulationLevel);
		infoJSson["dataStale"] = dataStale;
	 	var doc2 = new XMLHttpRequest();
   		doc2.open("PUT", boilerValuesFile);
   		doc2.send(JSON.stringify(infoJSson));
	}

	/*
	 * One refresh round: six hcb_rrd loggers plus getThermostatInfo. boilervalues.txt is
	 * written once all seven answers are in, so it holds the values of this round, and
	 * only after at least one value has been received (no zeros after a restart).
	 */
	function refreshBoilerValues() {
		abortRequests("values");	// a request from the previous round still hanging
		valuesRound++;
		var round = valuesRound;
		var outstanding = 7;
		var newestSampleTime = "";

		var done = function(sample) {
			if (round !== valuesRound) {
				return;		// answer of an aborted round
			}
			if (sample) {
				lastValidSampleMs = new Date().getTime();
				newestSampleTime = sample.time;
			}
			outstanding--;
			if (outstanding === 0) {
				if (newestSampleTime !== "") {
					measuredTime = newestSampleTime;
				}
				updateStale();
				if (hasAnyValue()) {
					writeBoilerValues();
				}
			}
		};

		var now = new Date().getTime() - 300000;  // 5 min interval
		var fullDateStr = i18n.dateTime(now, i18n.cent_yes) + " " + i18n.dateTime(now, i18n.time_yes);
		sampleTime = fullDateStr;
		getBoilerParameter("values", "thermstat_realTemps", "roomTemp", "rra=30days", fullDateStr, done);
		getBoilerParameter("values", "thermstat_boilerRetTemp", "boilerInTemp", "rra=30days", fullDateStr, done);
		getBoilerParameter("values", "thermstat_boilerTemp", "boilerOutTemp", "rra=30days", fullDateStr, done);
		getBoilerParameter("values", "thermstat_boilerSetpoint", "boilerSetpoint", "rra=30days", fullDateStr, done);
		getBoilerParameter("values", "thermstat_boilerChPressure", "boilerPressure", "rra=30days", fullDateStr, done);
		getBoilerParameter("values", "thermstat_setpoint", "roomTempSetpoint", "rra=30days", fullDateStr, done);
		getThermostatInfo(function() { done(null); });
	}

	/*
	 * Burner minutes are logged once an hour (rra=5yrhours), so "now" is the last hourly
	 * sample and the day start is the sample around today 00:00. Both use today's date for
	 * the end of the window, also between 00:00 and 01:00.
	 */
	function refreshBurnerMinutes() {
		abortRequests("minutes");
		var nowMs = new Date().getTime();
		var hourAgoMs = nowMs - 3600000;  // 1 hour interval updates by Toon
		var yesterdayMs = nowMs - 86400000;

		var fromToNow = i18n.dateTime(hourAgoMs, i18n.cent_yes) + " " + i18n.dateTime(hourAgoMs, i18n.time_yes) + "&to=" + i18n.dateTime(nowMs, i18n.cent_yes) + " " + i18n.dateTime(nowMs, i18n.time_yes);
		getBoilerParameter("minutes", "boiler_burner_minutes", "boilerBurnerMinutesNow", "rra=5yrhours", fromToNow, null);

		var fromToDayStart = i18n.dateTime(yesterdayMs, i18n.cent_yes) + " 23:59&to=" + i18n.dateTime(nowMs, i18n.cent_yes) + " 00:05";  // start of day
		getBoilerParameter("minutes", "boiler_burner_minutes", "boilerBurnerMinutesDayStart", "rra=5yrhours", fromToDayStart, null);
	}

    Timer {
	id: datetimeTimer
	interval: 60000  // update every minute
	triggeredOnStart: true
	running: false
	repeat: true
	onTriggered: refreshBoilerValues()
	}

    Timer {
	id: boilerMinutesTimer
	interval: 300000  // update every 5 minutes
	triggeredOnStart: true
	running: false
	repeat: true
	onTriggered: refreshBurnerMinutes()
	}
}
