// Logic tests for BoilerstatusApp.qml outside the Toon.
// Extracts the JavaScript functions from the QML file and runs them with a fake
// XMLHttpRequest, i18n and clock.  Run: node tests/run_tests.js
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const qml = fs.readFileSync(path.join(__dirname, "..", "BoilerstatusApp.qml"), "utf8");

function extractFunctions(src) {
	const out = [];
	const re = /\n\s*function (\w+)\s*\(/g;
	let m;
	while ((m = re.exec(src)) !== null) {
		let i = src.indexOf("{", m.index);
		let depth = 0, j = i;
		for (; j < src.length; j++) {
			if (src[j] === "{") depth++;
			else if (src[j] === "}") { depth--; if (depth === 0) break; }
		}
		out.push(src.slice(m.index, j + 1));
	}
	return out.join("\n");
}

function pad(n) { return (n < 10 ? "0" : "") + n; }

function makeApp(answers, nowMs) {
	const requests = [];
	const writes = [];
	const ctx = {
		boilerSetpoint: NaN, roomTempSetpoint: NaN, boilerPressure: NaN, roomTemp: NaN,
		boilerOutTemp: NaN, boilerInTemp: NaN, boilerModulationLevel: NaN,
		boilerBurnerMinutesNow: NaN, boilerBurnerMinutesDayStart: NaN,
		showPressureInDimState: true, sampleTime: "", measuredTime: "",
		lastValidSampleMs: 0, dataStale: true, staleAfterMs: 600000,
		activeRequests: { values: [], minutes: [] }, valuesRound: 0, ipToon: "127.0.0.1",
		settingsFile: "file:///mnt/data/tsc/boilerstatus.userSettings.json",
		legacySettingsFile: "file:///HCBv2/qml/apps/boilerstatus/showPressureInDimState.txt",
		boilerValuesFile: "file:///var/volatile/tmp/boilervalues.txt",
		console: { log: function() {} },
		i18n: {
			cent_yes: "date", time_yes: "time",
			dateTime: function(ms, what) {
				const d = new Date(ms);
				return what === "date" ? pad(d.getDate()) + "-" + pad(d.getMonth() + 1) + "-" + d.getFullYear()
				                       : pad(d.getHours()) + ":" + pad(d.getMinutes());
			},
			number: function(v, dec) { return v.toFixed(dec); }
		},
		Date: function(ms) { return ms === undefined ? new Date(nowMs) : new Date(ms); },
		XMLHttpRequest: function() {
			const xhr = this;
			xhr.readyState = 0; xhr.status = 0; xhr.responseText = "";
			xhr.open = function(method, url) { xhr.method = method; xhr.url = url; };
			xhr.send = function(body) {
				if (xhr.method === "PUT") { writes.push({ url: xhr.url, body: body }); return; }
				requests.push(xhr);
			};
			xhr.abort = function() { xhr.aborted = true; xhr.readyState = 4; xhr.status = 0; xhr.onreadystatechange && xhr.onreadystatechange(); };
			xhr.respond = function() {
				if (xhr.aborted) return;
				const a = answers(xhr.url);
				xhr.readyState = 4; xhr.status = a.status; xhr.responseText = a.body;
				xhr.onreadystatechange();
			};
		}
	};
	ctx.XMLHttpRequest.DONE = 4;
	const body = extractFunctions(qml);
	const names = (body.match(/function (\w+)\s*\(/g) || []).map(s => s.replace(/function |\s*\(/g, ""));
	const factory = new Function("ctx", "with (ctx) {\n" + body + "\nreturn {" + names.map(n => n + ":" + n).join(",") + "};\n}");
	const fns = factory(ctx);
	Object.assign(ctx, fns);
	ctx.requests = requests; ctx.writes = writes;
	ctx.respondAll = function() { requests.splice(0).forEach(r => r.respond()); };
	ctx.today = function() {
		return isNaN(ctx.boilerBurnerMinutesNow) || isNaN(ctx.boilerBurnerMinutesDayStart) ? NaN
			: Math.max(0, ctx.boilerBurnerMinutesNow - ctx.boilerBurnerMinutesDayStart);
	};
	return ctx;
}

function rrd(values) { return { status: 200, body: JSON.stringify(values) }; }

const healthy = function(url) {
	if (url.indexOf("happ_thermstat") >= 0) return { status: 200, body: JSON.stringify({ currentModulationLevel: "37" }) };
	if (url.indexOf("thermstat_boilerChPressure") >= 0) return rrd({ "30-11-2026 18:00:00": "1.6", "30-11-2026 18:01:00": "1.7", "30-11-2026 18:02:00": null });
	if (url.indexOf("thermstat_boilerTemp") >= 0) return rrd({ "30-11-2026 18:00:00": "55.5", "30-11-2026 18:01:00": "56" });
	return rrd({ "30-11-2026 18:00:00": "20.5" });
};

let passed = 0;
function test(name, fn) { fn(); passed++; console.log("ok - " + name); }

const evening = new Date(2026, 10, 30, 18, 5).getTime();

test("last valid sample wins, a trailing null is skipped", () => {
	const app = makeApp(healthy, evening);
	app.refreshBoilerValues(); app.respondAll();
	assert.strictEqual(app.boilerPressure, 1.7);
	assert.strictEqual(app.boilerOutTemp, 56);
	assert.strictEqual(app.boilerModulationLevel, 37);
	assert.strictEqual(app.measuredTime.length > 0, true);
	assert.strictEqual(app.dataStale, false);
});

test("boilervalues.txt is written once per round, after all seven answers", () => {
	const app = makeApp(healthy, evening);
	app.refreshBoilerValues();
	assert.strictEqual(app.requests.length, 7);
	const reqs = app.requests.splice(0);
	reqs.slice(0, 6).forEach(r => r.respond());
	assert.strictEqual(app.writes.length, 0);
	reqs[6].respond();
	assert.strictEqual(app.writes.length, 1);
	const data = JSON.parse(app.writes[0].body);
	assert.strictEqual(data.boilerPressure, 1.7);
	assert.strictEqual(data.boilerModulationLevel, 37);
	assert.strictEqual(app.writes[0].url, "file:///var/volatile/tmp/boilervalues.txt");
});

test("no zeros after start-up: nothing is written before any value arrived", () => {
	const app = makeApp(() => ({ status: 500, body: "" }), evening);
	app.refreshBoilerValues(); app.respondAll();
	assert.strictEqual(app.writes.length, 0);
	assert.ok(isNaN(app.boilerPressure));
	assert.strictEqual(app.formatValue(app.boilerPressure, 1), "-");
});

test("unknown logger, empty answer and invalid JSON keep the old value", () => {
	const app = makeApp(healthy, evening);
	app.refreshBoilerValues(); app.respondAll();
	const bad = makeApp(function(url) {
		if (url.indexOf("thermstat_boilerTemp") >= 0) return { status: 200, body: "unknown logger" };
		if (url.indexOf("thermstat_boilerRetTemp") >= 0) return rrd({});
		if (url.indexOf("happ_thermstat") >= 0) return { status: 200, body: "<html>" };
		return rrd({ "30-11-2026 18:00:00": null });
	}, evening);
	bad.boilerOutTemp = 56; bad.boilerInTemp = 40; bad.boilerModulationLevel = 37; bad.roomTemp = 20.5;
	bad.refreshBoilerValues(); bad.respondAll();
	assert.strictEqual(bad.boilerOutTemp, 56);
	assert.strictEqual(bad.boilerInTemp, 40);
	assert.strictEqual(bad.boilerModulationLevel, 37);
	assert.strictEqual(bad.roomTemp, 20.5);
	const data = JSON.parse(bad.writes[0].body);
	assert.strictEqual(data.boilerPressure, null);	// never received: null, not 0
	assert.strictEqual(data.dataStale, true);
});

test("a boiler temperature of 0 means not reported: shown as - and written as null", () => {
	const app = makeApp(function(url) {
		if (url.indexOf("thermstat_boilerRetTemp") >= 0) return rrd({ "30-11-2026 18:00:00": "0.00" });
		return healthy(url);
	}, evening);
	app.boilerInTemp = 40;
	app.refreshBoilerValues(); app.respondAll();
	assert.strictEqual(app.formatValue(app.boilerInTemp, 1), "-");
	assert.strictEqual(app.boilerOutTemp, 56);
	const data = JSON.parse(app.writes[0].body);
	assert.strictEqual(data.boilerInTemp, null);
	assert.strictEqual(data.boilerOutTemp, 56);
	assert.strictEqual(data.boilerModulationLevel, 37);
});

test("a hanging request is aborted on the next round", () => {
	const app = makeApp(healthy, evening);
	app.refreshBoilerValues();
	const first = app.requests.splice(0);
	app.refreshBoilerValues();
	assert.ok(first.every(r => r.aborted));
	assert.strictEqual(app.writes.length, 0);
	app.respondAll();
	assert.strictEqual(app.writes.length, 1);
	assert.strictEqual(app.activeRequests.values.length, 0);
});

test("values become stale after 10 minutes without a valid sample", () => {
	const app = makeApp(healthy, evening);
	app.refreshBoilerValues(); app.respondAll();
	assert.strictEqual(app.dataStale, false);
	app.lastValidSampleMs = evening - 11 * 60000;
	app.updateStale();
	assert.strictEqual(app.dataStale, true);
});

function burnerAnswers(url) {
	// cumulative counter: 1000 at the start of 30-11, 1200 at the start of 1-12, 1210 at 1-12 00:00+
	const m = /from=([^&]*)&to=(.*)$/.exec(url);
	const from = m[1], to = m[2];
	if (to.indexOf(" 00:05") >= 0) {
		if (to.indexOf("01-12-2026") === 0) return rrd({ "01-12-2026 00:00:00": "1200" });
		return rrd({ "30-11-2026 00:00:00": "1000" });
	}
	if (to.slice(0, 10) < from.slice(0, 10) && to.slice(6, 10) === from.slice(6, 10) && to.slice(3, 5) === from.slice(3, 5)) return rrd({});
	if (to.indexOf("01-12-2026") === 0) return rrd({ "01-12-2026 00:00:00": "1200" });
	return rrd({ "30-11-2026 18:00:00": "1150" });
}

test("burner minutes during the day", () => {
	const app = makeApp(burnerAnswers, evening);
	app.refreshBurnerMinutes(); app.respondAll();
	assert.strictEqual(app.today(), 150);
	assert.ok(app.requests.length === 0);
});

test("burner minutes between 00:00 and 01:00 use today's date (no negative value)", () => {
	const app = makeApp(burnerAnswers, new Date(2026, 11, 1, 0, 30).getTime());
	app.refreshBurnerMinutes();
	const urls = app.requests.map(r => r.url);
	assert.ok(urls[0].indexOf("&to=01-12-2026 00:30") >= 0, urls[0]);
	assert.ok(urls[1].indexOf("from=30-11-2026 23:59&to=01-12-2026 00:05") >= 0, urls[1]);
	app.respondAll();
	assert.strictEqual(app.today(), 0);
});

test("settings: new JSON file, falls back to the old txt file", () => {
	const app = makeApp(function(url) {
		if (url.indexOf("userSettings") >= 0) return { status: 200, body: "" };
		return { status: 200, body: "false" };
	}, evening);
	app.readDefaults(); app.respondAll(); app.respondAll();
	assert.strictEqual(app.showPressureInDimState, false);
	app.showPressureInDimState = true;
	app.saveShowPressureInDimState();
	assert.deepStrictEqual(JSON.parse(app.writes[0].body), { showPressureInDimState: true });
	assert.strictEqual(app.writes[0].url, "file:///mnt/data/tsc/boilerstatus.userSettings.json");
});

console.log(passed + " tests passed");
