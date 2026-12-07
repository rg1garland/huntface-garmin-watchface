import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Weather;
import Toybox.WatchUi;

class HuntFaceView extends WatchUi.WatchFace {

    // ---- Fixed colors ----
    private const WHITE = 0xF4F5F0;
    private const MUTED = 0x9BB4B1;
    private const YELLOW = 0xF6CF35;
    private const GREEN = 0x25C68A;
    private const ORANGE = 0xF17A3D;
    private const RED = 0xF13D3D;
    private const BROWN = 0x8A4B2A;

    private const STEP_GOAL = 10000;
    private const CALORIE_GOAL = 1000;

    // Shooting light window: minutes before sunrise / after sunset.
    // Change these two numbers to match your state's rules
    // (for example 0 and 0 for sunrise-to-sunset).
    private const MORNING_OFFSET_MIN = 30;
    private const EVENING_OFFSET_MIN = 30;

    // ---- Day / night colors ----
    // Order in every list:  0 = day (teal),  1 = night (dark gray)
    // _bgCols     flat background color (also used to cut icon details)
    // _trackCols  empty part of the step / calorie bars
    // _accentCols the seconds
    // _iconCols   the icons
    private var _bgCols as Array<Number> = [0x124C4E, 0x2C2D2D];
    private var _trackCols as Array<Number> = [0x2C6E6B, 0x4A4D4D];
    private var _accentCols as Array<Number> = [0x296D6A, 0x8A8F8F];
    private var _iconCols as Array<Number> = [0x03201F, 0xC9CDCD];

    // Colors in use right now (set when day / night changes)
    private var _bgCol as Number = 0x124C4E;
    private var _trackCol as Number = 0x2C6E6B;
    private var _accentCol as Number = 0x296D6A;
    private var _iconCol as Number = 0x03201F;
    private var _period as Number = -1;

    // ---- Time font switch ----
    // false = your Zyrex font     true = Garmin's built-in big number font
    private var _useSystemFont as Boolean = false;

    // ---- State ----
    private var _bg as WatchUi.BitmapResource? = null;
    private var _shootIcon as WatchUi.BitmapResource? = null;
    private var _timeFont as WatchUi.FontResource? = null;
    private var _outFont as WatchUi.FontResource? = null;
    private var _sleeping as Boolean = false;
    private var _lastRefresh as Number = 0;
    private var _lastPressure as Number = 0;
    private var _cond as Weather.CurrentConditions? = null;
    private var _sunrise as Time.Moment? = null;
    private var _sunset as Time.Moment? = null;
    private var _pressPa as Float? = null;
    private var _pressTrend as Number = 0;
    private var _dirs as Array<String> = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"];
    private var _weekdays as Array<String> = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

    function initialize() {
        WatchFace.initialize();
    }

    // The background and shooting icon are loaded in drawFace, because
    // they depend on day / night.
    function onLayout(dc as Dc) as Void {
        _timeFont = WatchUi.loadResource(Rez.Fonts.ZyrexTime) as WatchUi.FontResource;
        _outFont = WatchUi.loadResource(Rez.Fonts.ZyrexOutline) as WatchUi.FontResource;
    }

    function onEnterSleep() as Void {
        _sleeping = true;
        WatchUi.requestUpdate();
    }

    function onExitSleep() as Void {
        _sleeping = false;
        WatchUi.requestUpdate();
    }

    // ==================================================================
    // FONTS
    //   time:    Zyrex (or Garmin's big number font, see _useSystemFont)
    //   others:  built-in Garmin fonts
    //            FONT_SYSTEM_XTINY (smallest), FONT_XTINY, FONT_TINY, FONT_SMALL
    // ==================================================================
    private function timeFont() as Graphics.FontType {
        if (_useSystemFont) { return Graphics.FONT_NUMBER_THAI_HOT; }
        if (_timeFont != null) { return _timeFont as Graphics.FontType; }
        return Graphics.FONT_NUMBER_HOT;
    }

    private function secondsFont() as Graphics.FontType {
        return Graphics.FONT_TINY;
    }

    private function dateFont() as Graphics.FontType {
        return Graphics.FONT_SYSTEM_XTINY;
    }

    private function metricFont() as Graphics.FontType {
        return Graphics.FONT_XTINY;
    }

    // Wind direction + speed (top left). Smaller than the other metrics.
    // To make it bigger again, change this to Graphics.FONT_XTINY.
    private function windFont() as Graphics.FontType {
        return Graphics.FONT_SYSTEM_XTINY;
    }

    // ==================================================================
    // DAY / NIGHT
    //   0 = day  (sunrise to sunset)   teal background
    //   1 = night (sunset to sunrise)  dark gray background
    // ==================================================================
    private function computePeriod(nowV as Number) as Number {
        var sr = _sunrise;
        var ss = _sunset;
        if (sr == null || ss == null) {
            // No sun data: go by the clock (6 am to 6 pm = day)
            var h = System.getClockTime().hour;
            if (h >= 6 && h < 18) { return 0; }
            return 1;
        }
        if (nowV >= (sr as Time.Moment).value() && nowV < (ss as Time.Moment).value()) {
            return 0;
        }
        return 1;
    }

    // Loads the background and shooting icon for day or night, one at a
    // time, and switches the colors to match.
    private function loadPeriod(p as Number) as Void {
        _bg = null;
        _shootIcon = null;
        if (p == 1) {
            _bg = WatchUi.loadResource(Rez.Drawables.TopoDark) as WatchUi.BitmapResource;
            _shootIcon = WatchUi.loadResource(Rez.Drawables.ShootNight) as WatchUi.BitmapResource;
        } else {
            _bg = WatchUi.loadResource(Rez.Drawables.TopoBg) as WatchUi.BitmapResource;
            _shootIcon = WatchUi.loadResource(Rez.Drawables.shoot_icon) as WatchUi.BitmapResource;
        }
        _bgCol = _bgCols[p];
        _trackCol = _trackCols[p];
        _accentCol = _accentCols[p];
        _iconCol = _iconCols[p];
        _period = p;
    }

    // ==================================================================
    // MAIN DRAW (wrapped so any error is shown on screen, not a blank face)
    // ==================================================================
    function onUpdate(dc as Dc) as Void {
        try {
            drawFace(dc);
        } catch (e) {
            var msg = e.getErrorMessage();
            if (msg == null) { msg = "Unknown error"; }
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.clear();
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, Graphics.FONT_XTINY, msg,
                        Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            e.printStackTrace();
        }
    }

    private function drawFace(dc as Dc) as Void {
        var width = dc.getWidth();
        var height = dc.getHeight();
        var centerX = width / 2;
        var centerY = height / 2;
        var clock = System.getClockTime();
        var is24 = System.getDeviceSettings().is24Hour;

        if (_sleeping) {
            drawSleep(dc, width, height, clock, is24);
            return;
        }

        var nowV = Time.now().value();
        if (_lastRefresh == 0 || nowV - _lastRefresh >= 60) {
            refreshData(nowV);
            _lastRefresh = nowV;
        }

        // ---- Day / night: background + colors ----
        var period = computePeriod(nowV);
        if (period != _period) {
            loadPeriod(period);
        }

        // ---- Background ----
        dc.setColor(_bgCol, _bgCol);
        dc.clear();
        drawTopographyBackground(dc, width, height, centerX, centerY);

        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        var mid = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var mf = metricFont();

        // ---- Key row heights ----
        // dateY  = date at the top edge of the screen
        // topY   = wind / temperature row
        var dateY = (height * 0.07).toNumber();
        var topY = (height * 0.24).toNumber();

        // ---- Time block (big digits), centered on the screen ----
        // Sizes are measured from the font itself.
        //   digitH = height of the digits themselves
        //   yOff   = empty space above the digits inside the font line
        //   blockH = hours + gap + minutes + gap + seconds, all together
        // The block is centered on the middle of the screen, then moved
        // down by timeShift so the hours clear the wind / temperature row.
        //   timeShift bigger = time lower     smaller = time higher
        // To tighten / loosen the digits: change gap.
        var tf = timeFont();
        var fh = dc.getFontHeight(tf);
        var digitH = (fh * 55) / 85;
        var yOff = (fh * 12) / 85;
        if (_useSystemFont) {
            // Built-in font: digits fill roughly 70% of the line height
            digitH = (fh * 70) / 100;
            yOff = (fh - digitH) / 2;
        }
        var gap = 8;
        var timeShift = 20;
        var sf = secondsFont();
        var sh = dc.getFontHeight(sf);
        var blockH = digitH * 2 + gap + 8 + sh;
        var timeTop = centerY - blockH / 2 + timeShift;   // top edge of the hour digits
        var hourY = timeTop - yOff + fh / 2;
        var minY = hourY + digitH + gap;
        var secY = timeTop + digitH * 2 + gap + 8 + sh / 2;   // just under the minutes

        // ---- Date (top edge of the screen, centered) ----
        var d = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var dayNum = d.day < 10 ? "0" + d.day.toString() : d.day.toString();
        var dateStr = _weekdays[(d.day_of_week as Number) - 1] + " " + dayNum;
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(centerX, dateY, dateFont(), dateStr, mid);

        // ---- Hours: black with a white outline ----
        var hour = clock.hour;
        if (!is24) {
            hour = hour % 12;
            if (hour == 0) { hour = 12; }
        }
        drawOutlinedText(dc, centerX, hourY, tf, hour.format("%02d"));

        // ---- Minutes: white ----
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(centerX, minY, tf, clock.min.format("%02d"), mid);

        // ---- Seconds: bold, accent color ----
        // Updates every second while the watch is awake.
        dc.setColor(_accentCol, Graphics.COLOR_TRANSPARENT);
        drawBoldText(dc, centerX, secY, sf, clock.sec.format("%02d"), mid);

        // ---- Live data ----
        var steps = 0;
        var calories = 0;
        var recovery = -1;
        var info = ActivityMonitor.getInfo();
        if (info != null) {
            if (info.steps != null) { steps = info.steps as Number; }
            if (info.calories != null) { calories = info.calories as Number; }
            if (info.timeToRecovery != null) { recovery = info.timeToRecovery as Number; }
        }

        var hrStr = "--";
        var act = Activity.getActivityInfo();
        if (act != null && act.currentHeartRate != null) {
            hrStr = (act.currentHeartRate as Number).toString();
        }

        var metric = System.getDeviceSettings().distanceUnits == System.UNIT_METRIC;

        // ---- ROW HEIGHTS (equal spacing) ----
        // Top row (wind / temperature) and bottom row (sunrise / sunset)
        // are fixed. The two rows between them are spaced evenly.
        var sunY = (height * 0.65).toNumber();
        var pitch = (sunY - topY) / 3;
        var row2Y = topY + pitch;          // steps  / heart rate
        var row3Y = topY + pitch * 2;      // calories / recovery

        // ---- LEFT COLUMN ----
        var windIconX = 58;
        var windTextX = 84;
        var iconX = 38;
        var textX = 64;

        drawWindIcon(dc, windIconX, topY);
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(windTextX, topY, windFont(), windText(metric), left);

        drawTracksIcon(dc, iconX, row2Y);
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(textX, row2Y, mf, steps.toString(), left);
        drawProgress(dc, iconX - 13, row2Y + 16, 75, steps, STEP_GOAL, YELLOW);

        drawFireIcon(dc, iconX, row3Y);
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(textX, row3Y, mf, calories.toString(), left);
        drawProgress(dc, iconX - 13, row3Y + 16, 75, calories, CALORIE_GOAL, ORANGE);

        // Sunrise: icon, hour over minutes, small AM/PM to the right of them
        drawSunIcon(dc, 44, sunY, true);
        drawStackedTime(dc, 68, sunY, _sunrise, is24);

        // ---- RIGHT COLUMN ----
        var rIconX = 306;
        var rTextX = 331;

        drawTempIcon(dc, rIconX - 4, topY);
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(rTextX - 4, topY, mf, tempText(metric), left);

        drawHeartIcon(dc, rIconX, row2Y);
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(rTextX, row2Y, mf, hrStr, left);

        drawMuscleIcon(dc, rIconX, row3Y);
        var recNum = recovery >= 0 ? recovery.toString() : "--";
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(rTextX, row3Y, mf, recNum, left);
        // Lowercase "hr" right after the number
        var recW = dc.getTextWidthInPixels(recNum, mf);
        dc.drawText(rTextX + recW + 4, row3Y, mf, "hr", left);

        // Sunset
        drawSunIcon(dc, 306, sunY, false);
        drawStackedTime(dc, 332, sunY, _sunset, is24);

        // ---- LOWER ROW: shooting light (left) and pressure (right) ----
        // Each group is centered on 1/4 and 3/4 of the screen width,
        // then pulled toward the center line by "inset" pixels.
        // To move them closer to the center: make inset bigger.
        // To move them back out: make it smaller (0 = exactly 1/4 and 3/4).
        // To move them up or down: change 0.81.
        var lowY = (height * 0.81).toNumber();
        var inset = 12;
        var leftCx = width / 4 + inset;
        var rightCx = (width * 3) / 4 - inset;

        // Shooting light.
        //   open   : time left today   (white, red in the last 30 min)
        //   closed : time until it opens again, even overnight (yellow)
        //   no sun data: "-- M" in gray
        var mins = shootingMinutes(nowV);
        var mStr = "";
        var mColor = WHITE;
        if (mins == -2) {
            mStr = "-- M";
            mColor = MUTED;
        } else if (mins == -1) {
            var until = minutesUntilOpen(nowV);
            if (until >= 0) {
                mStr = durationText(until);
                mColor = YELLOW;
            } else {
                mStr = "0 M";
                mColor = MUTED;
            }
        } else {
            mStr = durationText(mins);
            mColor = mins <= 30 ? RED : WHITE;
        }

        // Your shoot icon image (day or night version), 6 px gap, then
        // the text. The image size is read from the file.
        var mW = dc.getTextWidthInPixels(mStr, mf);
        var shoot = _shootIcon;
        var iconW = 38;
        var iconH = 38;
        if (shoot != null) {
            iconW = shoot.getWidth();
            iconH = shoot.getHeight();
        }
        var rStart = leftCx - (iconW + 6 + mW) / 2;
        if (shoot != null) {
            dc.drawBitmap(rStart, lowY - iconH / 2, shoot);
        } else {
            drawRifleIcon(dc, rStart + 14, lowY);
        }
        dc.setColor(mColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(rStart + iconW + 6, lowY, mf, mStr, left);

        // Pressure: gauge is 24 px wide, 8 px gap, text, then trend arrow
        var pStr = pressureText(metric);
        var pW = dc.getTextWidthInPixels(pStr, mf);
        var pStart = rightCx - (52 + pW) / 2;
        drawGaugeIcon(dc, pStart + 12, lowY);
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(pStart + 32, lowY, mf, pStr, left);
        drawTrendArrow(dc, pStart + 32 + pW + 14, lowY, _pressTrend);

        // ---- Battery (bottom, small, no percentage) ----
        drawBattery(dc, centerX, (height * 0.945).toNumber());
    }

    // Low-power (always-on) screen
    private function drawSleep(dc as Dc, w as Number, h as Number, clock as System.ClockTime, is24 as Boolean) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        var mid = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var shift = ((clock.min % 5) - 2) * 3;
        var hour = clock.hour;
        if (!is24) {
            hour = hour % 12;
            if (hour == 0) { hour = 12; }
        }
        dc.setColor(MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2 + shift, h / 2 - 10 + shift, Graphics.FONT_NUMBER_MEDIUM,
                    hour.format("%02d") + ":" + clock.min.format("%02d"), mid);
        var d = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        dc.setColor(_trackCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2 + shift, h / 2 + 55 + shift, Graphics.FONT_XTINY,
                    _weekdays[(d.day_of_week as Number) - 1] + " " + d.day.format("%02d"), mid);
    }

    // ==================================================================
    // BACKGROUND: topographic image for day or night
    // ==================================================================
    private function drawTopographyBackground(dc as Dc, w as Number, h as Number, cx as Number, cy as Number) as Void {
        var bg = _bg;
        if (bg != null) {
            dc.drawBitmap(0, 0, bg);
        }
    }

    // ==================================================================
    // BOLD TEXT: built-in fonts have one weight, so the text is drawn
    // four times, 1 px apart, to thicken the strokes.
    // Set the color with dc.setColor before calling.
    // ==================================================================
    private function drawBoldText(dc as Dc, x as Number, y as Number, font as Graphics.FontType, text as String, just as Number) as Void {
        dc.drawText(x, y, font, text, just);
        dc.drawText(x + 1, y, font, text, just);
        dc.drawText(x, y + 1, font, text, just);
        dc.drawText(x + 1, y + 1, font, text, just);
    }

    // ==================================================================
    // OUTLINED TEXT: black digits with a white outline, centered on x / y.
    // Zyrex: the outline comes from its own font (zyrex_outline), drawn
    // once in white, then the normal digits go on top in black.
    // Built-in font (or if that font is missing): the white digits are
    // drawn 8 times around the spot, 2 px away, then black on top.
    // ==================================================================
    private function drawOutlinedText(dc as Dc, x as Number, y as Number, font as Graphics.FontType, text as String) as Void {
        var just = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        if (_outFont != null && !_useSystemFont) {
            dc.drawText(x, y, _outFont as Graphics.FontType, text, just);
        } else {
            dc.drawText(x - 2, y - 2, font, text, just);
            dc.drawText(x, y - 2, font, text, just);
            dc.drawText(x + 2, y - 2, font, text, just);
            dc.drawText(x - 2, y, font, text, just);
            dc.drawText(x + 2, y, font, text, just);
            dc.drawText(x - 2, y + 2, font, text, just);
            dc.drawText(x, y + 2, font, text, just);
            dc.drawText(x + 2, y + 2, font, text, just);
        }
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, text, just);
    }

    // ==================================================================
    // DATA
    // ==================================================================
    // After tonight's shooting window closes (sunset + evening offset),
    // the sunrise / sunset below switch to tomorrow's, so the shooting
    // light countdown can show the time until tomorrow morning opens.
    private function refreshData(nowV as Number) as Void {
        _cond = Weather.getCurrentConditions();
        _sunrise = null;
        _sunset = null;

        var loc = findLocation();
        if (loc != null) {
            var now = Time.now();
            var sr = Weather.getSunrise(loc, now);
            var ss = Weather.getSunset(loc, now);
            if (sr != null && ss != null) {
                if (now.value() >= ss.value() + eveningSecs()) {
                    var tmr = now.add(new Time.Duration(86400));
                    sr = Weather.getSunrise(loc, tmr);
                    ss = Weather.getSunset(loc, tmr);
                }
                _sunrise = sr;
                _sunset = ss;
            }
        }

        // Sea-level pressure if available, otherwise ambient pressure
        var act = Activity.getActivityInfo();
        if (act != null) {
            var p = act.meanSeaLevelPressure;
            if (p == null) {
                p = act.ambientPressure;
            }
            if (p != null) {
                _pressPa = p as Float;
            }
        }

        if (_lastPressure == 0 || nowV - _lastPressure >= 600) {
            _lastPressure = nowV;
            updatePressureTrend();
        }
    }

    // Wrapped in try/catch so missing sensor history can never crash the face.
    private function updatePressureTrend() as Void {
        try {
            var it = SensorHistory.getPressureHistory({
                :period => new Time.Duration(10800),
                :order => SensorHistory.ORDER_OLDEST_FIRST
            });
            var first = null;
            var last = null;
            var s = it.next();
            while (s != null) {
                if (s.data != null) {
                    if (first == null) { first = s.data; }
                    last = s.data;
                }
                s = it.next();
            }
            if (first != null && last != null) {
                var delta = (last as Float) - (first as Float);
                if (delta <= -100.0) {
                    _pressTrend = -1;
                } else if (delta >= 100.0) {
                    _pressTrend = 1;
                } else {
                    _pressTrend = 0;
                }
            }
        } catch (e) {
            _pressTrend = 0;
        }
    }

    private function findLocation() as Position.Location? {
        var loc = null;
        var c = _cond;
        if (c != null && c.observationLocationPosition != null) {
            loc = c.observationLocationPosition;
        }
        if (loc == null) {
            var pi = Position.getInfo();
            if (pi != null && pi.position != null && pi.accuracy != Position.QUALITY_NOT_AVAILABLE) {
                loc = pi.position;
            }
        }
        if (loc != null) {
            var deg = (loc as Position.Location).toDegrees();
            Application.Storage.setValue("lat", deg[0].toFloat());
            Application.Storage.setValue("lon", deg[1].toFloat());
            return loc as Position.Location;
        }
        var lat = Application.Storage.getValue("lat");
        var lon = Application.Storage.getValue("lon");
        if (lat != null && lon != null) {
            return new Position.Location({
                :latitude => lat as Float,
                :longitude => lon as Float,
                :format => :degrees
            });
        }
        return null;
    }

    private function morningSecs() as Number {
        return MORNING_OFFSET_MIN * 60;
    }

    private function eveningSecs() as Number {
        return EVENING_OFFSET_MIN * 60;
    }

    // Minutes of shooting light left while it is open.
    // -1 = closed right now, -2 = no sun data
    private function shootingMinutes(nowV as Number) as Number {
        if (_sunrise == null || _sunset == null) { return -2; }
        var start = (_sunrise as Time.Moment).value() - morningSecs();
        var end = (_sunset as Time.Moment).value() + eveningSecs();
        if (nowV < start || nowV >= end) { return -1; }
        return (end - nowV) / 60;
    }

    // Minutes until the next morning opening, while closed.
    // -1 = not counting down (already open, or no sun data)
    private function minutesUntilOpen(nowV as Number) as Number {
        if (_sunrise == null) { return -1; }
        var start = (_sunrise as Time.Moment).value() - morningSecs();
        if (nowV >= start) { return -1; }
        return (start - nowV + 59) / 60;
    }

    // 45 -> "45 M",  125 -> "2H05"
    private function durationText(mins as Number) as String {
        if (mins < 100) { return mins.toString() + " M"; }
        return (mins / 60).toString() + "H" + (mins % 60).format("%02d");
    }

    private function windText(metric as Boolean) as String {
        var c = _cond;
        if (c == null || c.windBearing == null) { return "--"; }
        var idx = ((((c.windBearing as Number) + 22) / 45) % 8);
        var s = _dirs[idx];
        if (c.windSpeed != null) {
            var spd = Math.round((c.windSpeed as Float) * (metric ? 3.6 : 2.23694)).toNumber();
            s = s + " " + spd.toString();
        }
        return s;
    }

    // No space before the degree sign so it stays on screen
    private function tempText(metric as Boolean) as String {
        var c = _cond;
        if (c == null || c.temperature == null) { return "--\u00B0"; }
        var t = (c.temperature as Number).toFloat();
        if (!metric) { t = t * 9.0 / 5.0 + 32.0; }
        return Math.round(t).toNumber().toString() + "\u00B0";
    }

    private function pressureText(metric as Boolean) as String {
        if (_pressPa == null) { return "--"; }
        var pa = _pressPa as Float;
        if (metric) {
            return (pa / 100.0).toNumber().toString();
        }
        return (pa * 0.0002953).format("%.1f");
    }

    // ==================================================================
    // WIDGET HELPERS
    // ==================================================================
    private function drawProgress(dc as Dc, x as Number, y as Number, width as Number, value as Number, goal as Number, color as Number) as Void {
        var fill = 0;
        if (goal > 0) { fill = (width * value) / goal; }
        if (fill > width) { fill = width; }
        dc.setColor(_trackCol, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, width, 4, 2);
        if (fill > 0) {
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, y, fill < 4 ? 4 : fill, 4, 2);
        }
    }

    // Hour over minutes (24 px apart, centered on y), with a small AM/PM
    // to the right of them, vertically centered between the two rows.
    private function drawStackedTime(dc as Dc, x as Number, y as Number, m as Time.Moment?, is24 as Boolean) as Void {
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        var mf = Graphics.FONT_SYSTEM_XTINY;
        var top = "--";
        var bot = "--";
        var suffix = "";

        if (m != null) {
            var i = Gregorian.info(m as Time.Moment, Time.FORMAT_SHORT);
            var hr = i.hour;
            if (!is24) {
                suffix = hr < 12 ? "AM" : "PM";
                hr = hr % 12;
                if (hr == 0) { hr = 12; }
            }
            top = hr.format("%02d");
            bot = i.min.format("%02d");
        }

        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y - 12, mf, top, left);
        dc.drawText(x, y + 12, mf, bot, left);

        if (suffix.length() > 0) {
            var tw = dc.getTextWidthInPixels(top, mf);
            var tw2 = dc.getTextWidthInPixels(bot, mf);
            if (tw2 > tw) { tw = tw2; }
            drawAmPm(dc, x + tw + 6, y, suffix.equals("PM"));
        }
    }

    // Tiny AM / PM drawn as line letters (10 px tall, white), about half
    // the height of the built-in text.
    // x = left edge of the letters, yc = vertical center.
    // To resize: change the 5s in y0 / y1 (bigger = taller).
    private function drawAmPm(dc as Dc, x as Number, yc as Number, isPm as Boolean) as Void {
        var y0 = yc - 5;
        var y1 = yc + 5;
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        var mx = x;
        if (isPm) {
            // P
            dc.drawLine(x, y0, x, y1);
            dc.drawLine(x, y0, x + 6, y0);
            dc.drawLine(x + 6, y0, x + 6, y0 + 5);
            dc.drawLine(x, y0 + 5, x + 6, y0 + 5);
            mx = x + 10;
        } else {
            // A
            dc.drawLine(x, y1, x + 4, y0);
            dc.drawLine(x + 4, y0, x + 8, y1);
            dc.drawLine(x + 2, y0 + 6, x + 6, y0 + 6);
            mx = x + 11;
        }
        // M
        dc.drawLine(mx, y1, mx, y0);
        dc.drawLine(mx, y0, mx + 4, y0 + 6);
        dc.drawLine(mx + 4, y0 + 6, mx + 8, y0);
        dc.drawLine(mx + 8, y0, mx + 8, y1);
        dc.setPenWidth(1);
    }

    // Small battery, centered on cx, no percentage text
    private function drawBattery(dc as Dc, cx as Number, y as Number) as Void {
        var pct = System.getSystemStats().battery.toNumber();
        var barW = 32;
        var barH = 10;
        var x0 = cx - (barW + 3) / 2;
        var top = y - barH / 2;
        var color = pct < 20 ? RED : GREEN;

        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawRectangle(x0, top, barW, barH);
        dc.fillRectangle(x0 + 2, top + 2, ((barW - 4) * pct) / 100, barH - 4);
        dc.fillRectangle(x0 + barW, top + 3, 3, barH - 6);
    }

    // ==================================================================
    // VECTOR ICONS (colors follow day / night)
    // ==================================================================
    private function drawWindIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(x - 12, y - 4, x + 4, y - 4);
        dc.drawArc(x + 4, y - 7, 3, Graphics.ARC_COUNTER_CLOCKWISE, 270, 90);
        dc.drawLine(x - 8, y + 2, x + 8, y + 2);
        dc.drawArc(x + 8, y - 1, 3, Graphics.ARC_COUNTER_CLOCKWISE, 270, 90);
        dc.drawLine(x - 12, y + 8, x + 1, y + 8);
        dc.drawArc(x + 1, y + 11, 3, Graphics.ARC_CLOCKWISE, 90, 270);
        dc.setPenWidth(1);
    }

    private function drawPaw(dc as Dc, x as Number, y as Number) as Void {
        dc.fillCircle(x, y + 2, 3);
        dc.fillCircle(x - 4, y - 2, 2);
        dc.fillCircle(x, y - 4, 2);
        dc.fillCircle(x + 4, y - 2, 2);
    }

    private function drawTracksIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        drawPaw(dc, x - 5, y + 6);
        drawPaw(dc, x + 5, y - 5);
    }

    private function drawFireIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        var flame = [
            [x, y - 13], [x + 5, y - 5], [x + 9, y + 3], [x + 6, y + 10],
            [x, y + 13], [x - 6, y + 10], [x - 9, y + 3], [x - 6, y - 2], [x - 3, y - 6]
        ] as Array<Graphics.Point2D>;
        dc.fillPolygon(flame);
        dc.setColor(_bgCol, Graphics.COLOR_TRANSPARENT);
        var inner = [
            [x, y + 1], [x + 4, y + 7], [x, y + 11], [x - 4, y + 7]
        ] as Array<Graphics.Point2D>;
        dc.fillPolygon(inner);
    }

    // rising = true -> arrow up (sunrise); false -> arrow down (sunset)
    private function drawSunIcon(dc as Dc, x as Number, y as Number, rising as Boolean) as Void {
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawArc(x, y + 6, 8, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
        dc.drawLine(x - 8, y - 1, x - 11, y - 4);
        dc.drawLine(x + 8, y - 1, x + 11, y - 4);
        dc.drawLine(x - 14, y + 8, x + 14, y + 8);
        dc.drawLine(x - 10, y + 12, x + 10, y + 12);
        dc.drawLine(x, y - 13, x, y - 6);
        if (rising) {
            dc.drawLine(x - 3, y - 10, x, y - 13);
            dc.drawLine(x + 3, y - 10, x, y - 13);
        } else {
            dc.drawLine(x - 3, y - 9, x, y - 6);
            dc.drawLine(x + 3, y - 9, x, y - 6);
        }
        dc.setPenWidth(1);
    }

    private function drawTempIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x - 7, y, 7);
        dc.setPenWidth(2);
        dc.drawLine(x - 7, y - 12, x - 7, y - 10);
        dc.drawLine(x - 18, y, x - 16, y);
        dc.drawLine(x - 15, y - 8, x - 14, y - 7);
        dc.drawLine(x - 15, y + 8, x - 14, y + 7);
        dc.setPenWidth(1);
        dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x + 5, y - 12, 7, 20, 3);
        dc.fillCircle(x + 8, y + 9, 6);
        dc.setColor(RED, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x + 7, y - 2, 3, 11);
        dc.fillCircle(x + 8, y + 9, 4);
    }

    private function drawHeartIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x - 6, y - 4, 6);
        dc.fillCircle(x + 6, y - 4, 6);
        var tri = [[x - 12, y - 2], [x + 12, y - 2], [x, y + 11]] as Array<Graphics.Point2D>;
        dc.fillPolygon(tri);
        dc.setColor(_bgCol, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(x - 9, y, x - 4, y);
        dc.drawLine(x - 4, y, x - 2, y - 5);
        dc.drawLine(x - 2, y - 5, x + 1, y + 5);
        dc.drawLine(x + 1, y + 5, x + 3, y);
        dc.drawLine(x + 3, y, x + 9, y);
    }

    private function drawMuscleIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(5);
        dc.drawLine(x - 11, y + 9, x - 5, y - 1);
        dc.setPenWidth(4);
        dc.drawLine(x - 5, y - 1, x + 7, y - 7);
        dc.fillCircle(x + 9, y - 9, 4);
        dc.fillCircle(x - 3, y - 4, 5);
        dc.setPenWidth(2);
        dc.drawLine(x - 12, y - 10, x - 12, y - 4);
        dc.drawLine(x - 15, y - 7, x - 9, y - 7);
        dc.setPenWidth(1);
    }

    // Old rifle icon, only used if the shoot icon image fails to load
    private function drawRifleIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(BROWN, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(6);
        dc.drawLine(x - 14, y + 11, x - 3, y + 2);
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawLine(x - 3, y + 2, x + 14, y - 10);
        dc.setPenWidth(4);
        dc.drawLine(x - 1, y - 3, x + 8, y - 9);
        dc.setPenWidth(1);
        var tx = x + 13;
        var ty = y + 8;
        dc.setColor(RED, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawCircle(tx, ty, 7);
        dc.drawCircle(tx, ty, 3);
        dc.drawLine(tx - 10, ty, tx - 5, ty);
        dc.drawLine(tx + 5, ty, tx + 10, ty);
        dc.drawLine(tx, ty - 10, tx, ty - 5);
        dc.drawLine(tx, ty + 5, tx, ty + 10);
        dc.setPenWidth(1);
        var sx = x + 18;
        var sy = y - 14;
        dc.setColor(YELLOW, Graphics.COLOR_TRANSPARENT);
        var star = [
            [sx, sy - 6], [sx + 1, sy - 1], [sx + 6, sy], [sx + 1, sy + 1],
            [sx, sy + 6], [sx - 1, sy + 1], [sx - 6, sy], [sx - 1, sy - 1]
        ] as Array<Graphics.Point2D>;
        dc.fillPolygon(star);
    }

    private function drawGaugeIcon(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(_iconCol, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawArc(x, y, 12, Graphics.ARC_COUNTER_CLOCKWISE, 315, 225);
        dc.drawLine(x, y, x + 6, y - 7);
        dc.setPenWidth(1);
        dc.fillCircle(x, y, 2);
        dc.fillCircle(x - 5, y + 13, 1);
        dc.fillCircle(x, y + 13, 1);
        dc.fillCircle(x + 5, y + 13, 1);
    }

    // trend: -1 falling, 1 rising, 0 steady
    private function drawTrendArrow(dc as Dc, x as Number, y as Number, trend as Number) as Void {
        dc.setColor(MUTED, Graphics.COLOR_TRANSPARENT);
        if (trend == 0) {
            dc.fillRectangle(x - 6, y - 1, 12, 3);
        } else if (trend < 0) {
            dc.setPenWidth(3);
            dc.drawLine(x, y - 8, x, y + 2);
            dc.setPenWidth(1);
            var down = [[x - 6, y + 1], [x + 6, y + 1], [x, y + 9]] as Array<Graphics.Point2D>;
            dc.fillPolygon(down);
        } else {
            dc.setPenWidth(3);
            dc.drawLine(x, y + 8, x, y - 2);
            dc.setPenWidth(1);
            var up = [[x - 6, y - 1], [x + 6, y - 1], [x, y - 9]] as Array<Graphics.Point2D>;
            dc.fillPolygon(up);
        }
    }
}