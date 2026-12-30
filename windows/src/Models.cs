using System;
using System.Collections.Generic;
using System.Runtime.Serialization;

namespace WaterBuddy
{
    internal enum CatBreed
    {
        Siamese = 0, // 小暹罗
        British = 1, // 英短蓝猫
        Ragdoll = 2  // 小布偶
    }

    internal enum PetStyle
    {
        StyleA = 0, // 软萌绘本风 (19 poses)
        StyleB = 1  // 写实真猫风 (17 poses)
    }

    internal enum PoseId
    {
        Idle = 0,
        Thirsty = 1,
        TypingA = 2,
        TypingB = 3,
        PetHappy = 4,
        Sleep = 5,
        DrinkLap = 6,
        DrinkDone = 7,
        Dehydrated = 8,
        SedentaryFidget = 9,
        Stretch = 10,
        Roll = 11,
        Yawn = 12,
        PullKeyboard = 13,
        TypingFrustrated = 14,
        TypingFrantic = 15,
        HeadSlam = 16,
        // Style A exclusive poses:
        Dangling = 17,
        PokeBelly = 18
    }

    internal enum PetState
    {
        Idle = 0,
        SleepYawn = 1,
        Sleep = 2,
        SleepWakeStretch = 3,
        TypingReachBehind = 4,
        TypingPullArc = 5,
        TypingPullSettle = 6,
        TypingNormal = 7,
        TypingFrustrated = 8,
        TypingFrantic = 9,
        TypingHeadSlam = 10,
        TypingRecover = 11,
        Petting = 12,
        Bounce = 13,
        Thirsty = 14,
        Dehydrated = 15,
        Pouring = 16,
        Drinking = 17,
        DrinkDone = 18,
        Sedentary = 19,
        Stretching = 20,
        Rolling = 21,
        Dangling = 22,
        PokeBelly = 23
    }

    internal sealed class AppLaunchOptions
    {
        public bool DebugMode;
        public bool NoAutoStart;
        public bool StartMinimized;
        public bool OpenDashboardOnStart;
        public int OpenDashboardTab;
        public string PreviewState;
        public string OverrideStyle;
        public string OverrideBreed;
    }

    [DataContract]
    internal sealed class AppSettings
    {
        [DataMember] public int BreedIndex;              // 0 = Siamese, 1 = British, 2 = Ragdoll
        [DataMember] public int StyleIndex;              // 0 = StyleA (软萌绘本风), 1 = StyleB (写实真猫风)
        [DataMember] public int PetSizePx;               // 128 / 164 / 200
        [DataMember] public bool ShowBubbles;
        [DataMember] public int DailyGoalMl;             // default 2500
        [DataMember] public int CupSizeMl;               // default 500
        [DataMember] public int WaterIntervalMinMinutes; // default 30 (5..360)
        [DataMember] public int WaterIntervalMaxMinutes; // default 50 (5..360, >= min)
        [DataMember] public int ReminderAutoHideMinutes; // default 3 (1..15)
        [DataMember] public int SedentaryMinutes;        // default 60
        [DataMember] public int AwayResetMinutes;        // default 10
        [DataMember] public string QuietStart;           // default "23:30"
        [DataMember] public string QuietEnd;             // default "08:00"
        [DataMember] public bool AutoStart;
        [DataMember] public bool HasSavedPosition;
        [DataMember] public int PetX;
        [DataMember] public int PetY;
        [DataMember] public int MissedWaterCount;
        [DataMember] public string LastDrinkIsoUtc;

        public AppSettings()
        {
            BreedIndex = 0;
            StyleIndex = 0;
            PetSizePx = 164;
            ShowBubbles = true;
            DailyGoalMl = 2500;
            CupSizeMl = 500;
            WaterIntervalMinMinutes = 30;
            WaterIntervalMaxMinutes = 50;
            ReminderAutoHideMinutes = 3;
            SedentaryMinutes = 60;
            AwayResetMinutes = 10;
            QuietStart = "23:30";
            QuietEnd = "08:00";
            AutoStart = true;
            HasSavedPosition = false;
            PetX = 0;
            PetY = 0;
            MissedWaterCount = 0;
            LastDrinkIsoUtc = "";
        }

        public CatBreed Breed
        {
            get
            {
                if (BreedIndex == 1) return CatBreed.British;
                if (BreedIndex == 2) return CatBreed.Ragdoll;
                return CatBreed.Siamese;
            }
            set { BreedIndex = (int)value; }
        }

        public PetStyle Style
        {
            get { return StyleIndex == 1 ? PetStyle.StyleB : PetStyle.StyleA; }
            set { StyleIndex = value == PetStyle.StyleB ? 1 : 0; }
        }

        public int TargetCups
        {
            get
            {
                int goal = DailyGoalMl < 200 ? 200 : DailyGoalMl;
                int cup = CupSizeMl < 50 ? 50 : CupSizeMl;
                return Math.Max(1, (goal + cup - 1) / cup);
            }
        }

        public void Sanitize()
        {
            if (BreedIndex < 0 || BreedIndex > 2) BreedIndex = 0;
            if (StyleIndex != 0 && StyleIndex != 1) StyleIndex = 0;
            if (PetSizePx != 128 && PetSizePx != 164 && PetSizePx != 200)
            {
                if (PetSizePx < 146) PetSizePx = 128;
                else if (PetSizePx > 182) PetSizePx = 200;
                else PetSizePx = 164;
            }
            if (DailyGoalMl < 500) DailyGoalMl = 500;
            if (DailyGoalMl > 6000) DailyGoalMl = 6000;
            if (CupSizeMl < 100) CupSizeMl = 100;
            if (CupSizeMl > 1500) CupSizeMl = 1500;

            if (WaterIntervalMinMinutes < 5) WaterIntervalMinMinutes = 5;
            if (WaterIntervalMinMinutes > 360) WaterIntervalMinMinutes = 360;
            if (WaterIntervalMaxMinutes < 5) WaterIntervalMaxMinutes = 5;
            if (WaterIntervalMaxMinutes > 360) WaterIntervalMaxMinutes = 360;
            if (WaterIntervalMaxMinutes < WaterIntervalMinMinutes)
            {
                WaterIntervalMaxMinutes = WaterIntervalMinMinutes;
            }

            if (ReminderAutoHideMinutes < 1) ReminderAutoHideMinutes = 1;
            if (ReminderAutoHideMinutes > 15) ReminderAutoHideMinutes = 15;
            if (SedentaryMinutes < 15) SedentaryMinutes = 15;
            if (SedentaryMinutes > 180) SedentaryMinutes = 180;
            if (AwayResetMinutes < 3) AwayResetMinutes = 3;
            if (AwayResetMinutes > 60) AwayResetMinutes = 60;

            TimeSpan qs, qe;
            if (!TryParseTime(QuietStart, out qs)) QuietStart = "23:30";
            else QuietStart = string.Format("{0:D2}:{1:D2}", qs.Hours, qs.Minutes);
            if (!TryParseTime(QuietEnd, out qe)) QuietEnd = "08:00";
            else QuietEnd = string.Format("{0:D2}:{1:D2}", qe.Hours, qe.Minutes);

            if (MissedWaterCount < 0) MissedWaterCount = 0;
            if (MissedWaterCount > 20) MissedWaterCount = 20;
            if (LastDrinkIsoUtc == null) LastDrinkIsoUtc = "";
        }

        public static bool TryParseTime(string text, out TimeSpan result)
        {
            result = TimeSpan.Zero;
            if (string.IsNullOrEmpty(text)) return false;
            string[] parts = text.Trim().Split(':');
            if (parts.Length != 2) return false;
            int h, m;
            if (!int.TryParse(parts[0], out h) || !int.TryParse(parts[1], out m)) return false;
            if (h < 0 || h > 23 || m < 0 || m > 59) return false;
            result = new TimeSpan(h, m, 0);
            return true;
        }
    }

    [DataContract]
    internal sealed class DayRecord
    {
        [DataMember] public string Date; // "yyyy-MM-dd"
        [DataMember] public int Cups;
        [DataMember] public int TargetCups;

        public DayRecord()
        {
            Date = "";
            Cups = 0;
            TargetCups = 5;
        }

        public DayRecord(string date, int cups, int targetCups)
        {
            Date = date;
            Cups = cups;
            TargetCups = targetCups;
        }
    }

    [DataContract]
    internal sealed class WaterLogData
    {
        [DataMember] public List<DayRecord> Days;

        public WaterLogData()
        {
            Days = new List<DayRecord>();
        }

        public DayRecord GetOrCreateDay(DateTime localDate, int targetCups)
        {
            string key = localDate.ToString("yyyy-MM-dd");
            if (Days == null) Days = new List<DayRecord>();
            for (int i = 0; i < Days.Count; i++)
            {
                if (Days[i] != null && Days[i].Date == key)
                {
                    Days[i].TargetCups = targetCups;
                    return Days[i];
                }
            }
            DayRecord rec = new DayRecord(key, 0, targetCups);
            Days.Add(rec);
            PruneOldDays();
            return rec;
        }

        public int GetCups(DateTime localDate)
        {
            string key = localDate.ToString("yyyy-MM-dd");
            if (Days == null) return 0;
            for (int i = 0; i < Days.Count; i++)
            {
                if (Days[i] != null && Days[i].Date == key)
                {
                    return Math.Max(0, Days[i].Cups);
                }
            }
            return 0;
        }

        private void PruneOldDays()
        {
            if (Days == null || Days.Count <= 90) return;
            string cutoff = DateTime.Today.AddDays(-90).ToString("yyyy-MM-dd");
            Days.RemoveAll(delegate(DayRecord r)
            {
                return r == null || string.CompareOrdinal(r.Date, cutoff) < 0;
            });
        }
    }
}
