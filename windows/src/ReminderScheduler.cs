using System;
using System.Globalization;

namespace WaterBuddy
{
    internal sealed class ReminderScheduler
    {
        private readonly Random _rng;
        private readonly bool _debugMode;
        private DateTime _nextIdleActionUtc;
        private DateTime _nextWaterTriggerUtc;
        private bool _waterSuppressedWhileAwayOrQuiet;
        private DateTime _snoozeUntilUtc;

        public ReminderScheduler(bool debugMode, AppSettings initialSettings)
        {
            _rng = new Random();
            _debugMode = debugMode;
            _snoozeUntilUtc = DateTime.MinValue;
            DateTime now = DateTime.UtcNow;
            ScheduleNextIdleAction(now);
            ScheduleNextWaterReminder(initialSettings, now);
        }

        public bool IsSnoozed(DateTime nowUtc)
        {
            return nowUtc < _snoozeUntilUtc;
        }

        public void SnoozeFor(TimeSpan duration)
        {
            _snoozeUntilUtc = DateTime.UtcNow + duration;
        }

        public void ClearSnooze()
        {
            _snoozeUntilUtc = DateTime.MinValue;
        }

        public void ScheduleNextIdleAction(DateTime nowUtc)
        {
            if (_debugMode)
            {
                _nextIdleActionUtc = nowUtc.AddSeconds(_rng.Next(25, 45));
            }
            else
            {
                // Every 3 to 6 minutes
                _nextIdleActionUtc = nowUtc.AddSeconds(_rng.Next(180, 361));
            }
        }

        public void ScheduleNextWaterReminder(AppSettings settings, DateTime nowUtc)
        {
            _waterSuppressedWhileAwayOrQuiet = false;
            if (_debugMode)
            {
                _nextWaterTriggerUtc = nowUtc.AddSeconds(_rng.Next(18, 29));
                return;
            }
            int minMin = Math.Max(5, settings.WaterIntervalMinMinutes);
            int maxMin = Math.Max(minMin, settings.WaterIntervalMaxMinutes);
            int minSec = minMin * 60;
            int maxSec = maxMin * 60;
            int pickedSec = minSec >= maxSec ? minSec : _rng.Next(minSec, maxSec + 1);
            _nextWaterTriggerUtc = nowUtc.AddSeconds(pickedSec);
        }

        public bool ShouldStartIdleAction(DateTime nowUtc, out bool preferTyping)
        {
            preferTyping = false;
            if (nowUtc < _nextIdleActionUtc) return false;

            uint idleMs = NativeMethods.GetIdleMilliseconds();
            bool recentlyActive = idleMs < 20000;
            int roll = _rng.Next(100);
            preferTyping = recentlyActive ? (roll < 75) : (roll < 30);

            ScheduleNextIdleAction(nowUtc);
            return true;
        }

        public static bool IsQuietHours(AppSettings settings, DateTime localNow)
        {
            TimeSpan start, end;
            if (!AppSettings.TryParseTime(settings.QuietStart, out start) ||
                !AppSettings.TryParseTime(settings.QuietEnd, out end))
            {
                return false;
            }

            TimeSpan now = localNow.TimeOfDay;
            if (start == end) return false;
            if (start < end)
            {
                return now >= start && now < end;
            }
            return now >= start || now < end;
        }

        /// <summary>
        /// Checks random water interval trigger. Skips during quiet hours or while user is away;
        /// once user returns, cleanly re-rolls the next random interval to avoid flooding.
        /// </summary>
        public bool ShouldTriggerWaterReminder(AppSettings settings, DateTime nowUtc, DateTime localNow, TimeSpan awayThreshold)
        {
            bool quiet = IsQuietHours(settings, localNow);
            bool away = TimeSpan.FromMilliseconds(NativeMethods.GetIdleMilliseconds()) >= awayThreshold;

            if (quiet || away)
            {
                if (nowUtc >= _nextWaterTriggerUtc)
                {
                    _waterSuppressedWhileAwayOrQuiet = true;
                }
                return false;
            }

            if (_waterSuppressedWhileAwayOrQuiet)
            {
                ScheduleNextWaterReminder(settings, nowUtc);
                return false;
            }

            if (nowUtc >= _nextWaterTriggerUtc)
            {
                // Push next roll safely forward while reminder is showing; caller also re-rolls on drink or auto-hide.
                ScheduleNextWaterReminder(settings, nowUtc);
                return true;
            }

            return false;
        }

        public static bool ShouldShowDehydrated(AppSettings settings, DateTime nowUtc)
        {
            if (settings.MissedWaterCount >= 2)
            {
                return true;
            }
            if (settings.MissedWaterCount >= 1 && !string.IsNullOrEmpty(settings.LastDrinkIsoUtc))
            {
                DateTime lastDrink;
                if (DateTime.TryParseExact(
                    settings.LastDrinkIsoUtc,
                    "o",
                    CultureInfo.InvariantCulture,
                    DateTimeStyles.RoundtripKind,
                    out lastDrink))
                {
                    if ((nowUtc - lastDrink.ToUniversalTime()).TotalHours >= 3.5)
                    {
                        return true;
                    }
                }
            }
            return false;
        }
    }
}
