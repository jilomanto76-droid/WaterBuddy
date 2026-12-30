using System;
using System.Drawing;
using System.Globalization;
using System.Windows.Forms;

namespace WaterBuddy
{
    internal sealed class KittenAppContext : ApplicationContext
    {
        private readonly AppLaunchOptions _options;
        private readonly AppSettings _settings;
        private readonly WaterLogData _waterLog;
        private readonly Assets _assets;
        private readonly ActivityMonitor _activityMonitor;
        private readonly ReminderScheduler _scheduler;
        private readonly NotifyIcon _trayIcon;
        private readonly ContextMenuStrip _menu;
        private readonly ToolStripMenuItem _miStyleA;
        private readonly ToolStripMenuItem _miStyleB;
        private readonly ToolStripMenuItem[] _miBreeds;
        private readonly ToolStripMenuItem _miDangle;
        private readonly ToolStripMenuItem _miPoke;
        private readonly ToolStripMenuItem _miSnooze;
        private readonly ToolStripMenuItem _miAutoStart;
        private readonly PetForm _petForm;
        private readonly Timer _logicTimer;

        private DashboardForm _dashboard;
        private DateTime _currentDate;
        private bool _disposed;

        public KittenAppContext(AppLaunchOptions options)
        {
            _options = options ?? new AppLaunchOptions();
            _settings = Storage.LoadSettings();
            _waterLog = Storage.LoadWaterLog();
            _currentDate = DateTime.Today;

            if (!string.IsNullOrEmpty(_options.OverrideStyle))
            {
                string os = _options.OverrideStyle.Trim().ToLowerInvariant();
                if (os == "b" || os == "style_b") _settings.Style = PetStyle.StyleB;
                else if (os == "a" || os == "style_a") _settings.Style = PetStyle.StyleA;
            }

            if (!string.IsNullOrEmpty(_options.OverrideBreed))
            {
                string ob = _options.OverrideBreed.Trim().ToLowerInvariant();
                if (ob == "british" || ob == "bsh") _settings.Breed = CatBreed.British;
                else if (ob == "ragdoll" || ob == "rag") _settings.Breed = CatBreed.Ragdoll;
                else if (ob == "siamese" || ob == "sia") _settings.Breed = CatBreed.Siamese;
            }

            if (!_options.NoAutoStart && !Storage.SettingsFileExists() && _settings.AutoStart)
            {
                Storage.SetAutoStart(true);
            }

            _assets = new Assets(_settings.Breed, _settings.Style);
            _settings.Breed = _assets.CurrentBreed;
            _settings.Style = _assets.CurrentStyle;
            _activityMonitor = new ActivityMonitor();
            _scheduler = new ReminderScheduler(_options.DebugMode, _settings);

            _menu = BuildContextMenu(out _miStyleA, out _miStyleB, out _miBreeds, out _miDangle, out _miPoke, out _miSnooze, out _miAutoStart);
            SyncMenuChecks();

            _trayIcon = new NotifyIcon();
            _trayIcon.Icon = _assets.TrayIcon;
            _trayIcon.ContextMenuStrip = _menu;
            _trayIcon.Visible = true;
            _trayIcon.DoubleClick += delegate { OpenDashboard(0); };
            UpdateTrayTooltip();

            _petForm = new PetForm(_assets, _settings, _menu);
            _petForm.OpenDashboardRequested += delegate { OpenDashboard(0); };
            _petForm.DrinkCompleted += OnDrinkCompletedFromPet;
            _petForm.WaterReminderMissed += OnWaterReminderMissed;
            _petForm.SedentaryDismissedOrDone += OnSedentaryReset;
            _petForm.PositionSaved += OnPetPositionSaved;

            _petForm.ShowNoActivate();

            if (!string.IsNullOrEmpty(_options.PreviewState))
            {
                _petForm.SetForcedPoseForScreenshot(_options.PreviewState);
            }
            if (_options.OpenDashboardOnStart)
            {
                OpenDashboard(_options.OpenDashboardTab);
            }

            _logicTimer = new Timer();
            _logicTimer.Interval = _options.DebugMode ? 2000 : 10000;
            _logicTimer.Tick += OnLogicTick;
            _logicTimer.Start();
        }

        private ContextMenuStrip BuildContextMenu(
            out ToolStripMenuItem miStyleA,
            out ToolStripMenuItem miStyleB,
            out ToolStripMenuItem[] miBreeds,
            out ToolStripMenuItem miDangle,
            out ToolStripMenuItem miPoke,
            out ToolStripMenuItem miSnooze,
            out ToolStripMenuItem miAutoStart)
        {
            Font menuFont = new Font("Microsoft YaHei UI", 9.0f, FontStyle.Regular);
            ContextMenuStrip cms = new ContextMenuStrip();
            cms.Font = menuFont;

            ToolStripMenuItem miOpen = new ToolStripMenuItem("打开记录与设置");
            miOpen.Font = new Font("Microsoft YaHei UI", 9.0f, FontStyle.Bold);
            miOpen.Click += delegate { OpenDashboard(0); };
            cms.Items.Add(miOpen);

            ToolStripMenuItem miDrink = new ToolStripMenuItem("喝了一杯 (+1 杯)");
            miDrink.Click += delegate { AdjustCups(1); };
            cms.Items.Add(miDrink);

            cms.Items.Add(new ToolStripSeparator());

            ToolStripMenuItem miBreed = new ToolStripMenuItem("切换猫咪");
            CatBreed[] allBreeds = new CatBreed[] { CatBreed.Siamese, CatBreed.British, CatBreed.Ragdoll };
            miBreeds = new ToolStripMenuItem[allBreeds.Length];
            for (int bi = 0; bi < allBreeds.Length; bi++)
            {
                CatBreed targetBreed = allBreeds[bi];
                ToolStripMenuItem item = new ToolStripMenuItem(Assets.GetBreedDisplayName(targetBreed));
                item.Enabled = _assets.IsBreedAvailable(targetBreed);
                if (!item.Enabled) item.Text = item.Text + " (敬请期待)";
                item.Click += delegate { SwitchBreed(targetBreed); };
                miBreeds[bi] = item;
                miBreed.DropDownItems.Add(item);
            }
            cms.Items.Add(miBreed);

            ToolStripMenuItem miStyle = new ToolStripMenuItem("切换画风");
            miStyleA = new ToolStripMenuItem("软萌绘本风");
            miStyleA.Click += delegate { SwitchStyle(PetStyle.StyleA); };
            miStyleB = new ToolStripMenuItem("写实真猫风");
            miStyleB.Click += delegate { SwitchStyle(PetStyle.StyleB); };
            miStyle.DropDownItems.Add(miStyleA);
            miStyle.DropDownItems.Add(miStyleB);
            cms.Items.Add(miStyle);

            ToolStripMenuItem miPreview = new ToolStripMenuItem("演示动作");
            ToolStripMenuItem pWater = new ToolStripMenuItem("喝水提醒");
            pWater.Click += delegate { TriggerPreview("thirsty"); };
            ToolStripMenuItem pDehydrated = new ToolStripMenuItem("快渴死彩蛋");
            pDehydrated.Click += delegate { TriggerPreview("dehydrated"); };
            ToolStripMenuItem pSed = new ToolStripMenuItem("久坐提醒");
            pSed.Click += delegate { TriggerPreview("sedentary"); };
            ToolStripMenuItem pIdle = new ToolStripMenuItem("乖乖坐姿");
            pIdle.Click += delegate { TriggerPreview("idle"); };
            ToolStripMenuItem pSleep = new ToolStripMenuItem("趴着打盹");
            pSleep.Click += delegate { TriggerPreview("sleep"); };
            ToolStripMenuItem pType = new ToolStripMenuItem("敲小键盘");
            pType.Click += delegate { TriggerPreview("typing"); };
            ToolStripMenuItem pPet = new ToolStripMenuItem("抚摸眯眼");
            pPet.Click += delegate { TriggerPreview("pet"); };
            miDangle = new ToolStripMenuItem("拎后颈皮 (绘本专属)");
            miDangle.Click += delegate { TriggerPreview("dangling"); };
            miPoke = new ToolStripMenuItem("戳肚子 (绘本专属)");
            miPoke.Click += delegate { TriggerPreview("poke_belly"); };
            miPreview.DropDownItems.AddRange(new ToolStripItem[] {
                pWater, pDehydrated, pSed,
                new ToolStripSeparator(),
                pIdle, pSleep, pType, pPet,
                new ToolStripSeparator(),
                miDangle, miPoke
            });
            cms.Items.Add(miPreview);

            miSnooze = new ToolStripMenuItem("暂时躲起来 1 小时");
            miSnooze.Click += OnToggleSnooze;
            cms.Items.Add(miSnooze);

            ToolStripMenuItem miResetPos = new ToolStripMenuItem("重置位置到右下角");
            miResetPos.Click += delegate
            {
                _petForm.ResetToDefaultCorner();
                SaveSettingsSafe();
            };
            cms.Items.Add(miResetPos);

            cms.Items.Add(new ToolStripSeparator());

            miAutoStart = new ToolStripMenuItem("开机自动启动");
            miAutoStart.Click += OnToggleAutoStart;
            cms.Items.Add(miAutoStart);

            ToolStripMenuItem miExit = new ToolStripMenuItem("退出");
            miExit.Click += delegate { ExitThread(); };
            cms.Items.Add(miExit);

            cms.Opening += delegate { SyncMenuChecks(); };
            return cms;
        }

        private void SyncMenuChecks()
        {
            CatBreed[] allBreeds = new CatBreed[] { CatBreed.Siamese, CatBreed.British, CatBreed.Ragdoll };
            for (int i = 0; i < _miBreeds.Length && i < allBreeds.Length; i++)
            {
                _miBreeds[i].Checked = _settings.Breed == allBreeds[i];
            }
            bool hasA = _assets.IsStyleAvailable(_settings.Breed, PetStyle.StyleA);
            bool hasB = _assets.IsStyleAvailable(_settings.Breed, PetStyle.StyleB);
            _miStyleA.Enabled = hasA;
            _miStyleA.Text = hasA ? "软萌绘本风" : "软萌绘本风 (待补齐)";
            _miStyleB.Enabled = hasB;
            _miStyleB.Text = hasB ? "写实真猫风" : "写实真猫风 (待补齐)";
            bool isA = _settings.Style == PetStyle.StyleA;
            _miStyleA.Checked = isA;
            _miStyleB.Checked = !isA;
            _miDangle.Enabled = isA;
            _miPoke.Enabled = isA;
            _miAutoStart.Checked = _settings.AutoStart;
            _miSnooze.Text = _scheduler.IsSnoozed(DateTime.UtcNow)
                ? "立即召唤小猫"
                : "暂时躲起来 1 小时";
        }

        private void OnLogicTick(object sender, EventArgs e)
        {
            DateTime nowUtc = DateTime.UtcNow;
            DateTime localNow = DateTime.Now;

            if (localNow.Date != _currentDate)
            {
                _currentDate = localNow.Date;
                if (_dashboard != null && !_dashboard.IsDisposed && _dashboard.Visible)
                    _dashboard.RefreshDataView();
            }

            bool snoozed = _scheduler.IsSnoozed(nowUtc);
            _petForm.SetSnoozeHidden(snoozed);
            if (snoozed) return;

            bool fullscreen = FullscreenDetector.IsFullscreenActive();
            _petForm.SetFullscreenHidden(fullscreen);
            if (fullscreen) return;

            bool quiet = ReminderScheduler.IsQuietHours(_settings, localNow);

            TimeSpan sedThreshold = _options.DebugMode
                ? TimeSpan.FromSeconds(45)
                : TimeSpan.FromMinutes(_settings.SedentaryMinutes);
            TimeSpan awayThreshold = _options.DebugMode
                ? TimeSpan.FromSeconds(25)
                : TimeSpan.FromMinutes(_settings.AwayResetMinutes);

            bool sedentaryHit = _activityMonitor.PollAndCheckSedentary(sedThreshold, awayThreshold);

            if (_petForm.IsBusyWithReminderOrAction) return;

            if (!quiet && string.IsNullOrEmpty(_options.PreviewState))
            {
                if (_scheduler.ShouldTriggerWaterReminder(_settings, nowUtc, localNow, awayThreshold))
                {
                    double timeoutSec = _options.DebugMode ? 20 : _settings.ReminderAutoHideMinutes * 60.0;
                    if (ReminderScheduler.ShouldShowDehydrated(_settings, nowUtc))
                        _petForm.TriggerDehydratedReminder(true, timeoutSec);
                    else
                        _petForm.TriggerThirstyReminder(true, timeoutSec);
                    return;
                }

                if (sedentaryHit)
                {
                    double timeoutSec = _options.DebugMode ? 20 : _settings.ReminderAutoHideMinutes * 60.0;
                    _petForm.TriggerSedentaryReminder(true, timeoutSec);
                    return;
                }
            }

            if (string.IsNullOrEmpty(_options.PreviewState))
            {
                uint idleMs = NativeMethods.GetIdleMilliseconds();
                uint sleepIdleMs = _options.DebugMode ? 35000u : 180000u;
                if (idleMs >= sleepIdleMs)
                {
                    if (_petForm.CurrentState == PetState.Idle)
                        _petForm.TriggerSleepTheater(true, false);
                    return;
                }
                else
                {
                    _petForm.WakeFromAutoSleepIfIdle();
                }

                if (_petForm.CurrentState == PetState.Idle)
                {
                    bool preferTyping;
                    if (_scheduler.ShouldStartIdleAction(nowUtc, out preferTyping))
                    {
                        if (preferTyping)
                            _petForm.TriggerTypingTheater(false);
                        else
                            _petForm.TriggerSleepTheater(false, false);
                    }
                }
            }
        }

        private void OnDrinkCompletedFromPet()
        {
            AdjustCups(1);
        }

        private void AdjustCups(int delta)
        {
            DayRecord rec = _waterLog.GetOrCreateDay(DateTime.Today, _settings.TargetCups);
            rec.Cups = Math.Max(0, Math.Min(30, rec.Cups + delta));
            Storage.SaveWaterLog(_waterLog);

            if (delta > 0)
            {
                _settings.MissedWaterCount = 0;
                _settings.LastDrinkIsoUtc = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);
                _scheduler.ScheduleNextWaterReminder(_settings, DateTime.UtcNow);
                SaveSettingsSafe();
            }

            UpdateTrayTooltip();
            if (_dashboard != null && !_dashboard.IsDisposed)
                _dashboard.RefreshDataView();
        }

        private void OnWaterReminderMissed()
        {
            _settings.MissedWaterCount = Math.Min(20, _settings.MissedWaterCount + 1);
            _scheduler.ScheduleNextWaterReminder(_settings, DateTime.UtcNow);
            SaveSettingsSafe();
        }

        private void OnSedentaryReset()
        {
            _activityMonitor.ResetSession();
        }

        private void OnPetPositionSaved(int x, int y)
        {
            _settings.HasSavedPosition = true;
            _settings.PetX = x;
            _settings.PetY = y;
            SaveSettingsSafe();
        }

        private void SwitchBreed(CatBreed newBreed)
        {
            if (!_assets.IsBreedAvailable(newBreed)) return;
            PetStyle resolvedStyle = _assets.ResolveAvailableStyle(newBreed, _settings.Style);
            if (_settings.Breed == newBreed && _settings.Style == resolvedStyle && _assets.CurrentBreed == newBreed && _assets.CurrentStyle == resolvedStyle) return;
            _settings.Breed = newBreed;
            _settings.Style = resolvedStyle;
            _assets.SwitchPack(newBreed, resolvedStyle);
            _trayIcon.Icon = _assets.TrayIcon;
            _petForm.ForceRepaintStyleSwitch();
            SyncMenuChecks();
            SaveSettingsSafe();
            if (_dashboard != null && !_dashboard.IsDisposed)
            {
                _dashboard.RefreshBreedIcon();
                _dashboard.RefreshDataView();
            }
        }

        private void SwitchStyle(PetStyle newStyle)
        {
            if (!_assets.IsStyleAvailable(_settings.Breed, newStyle)) return;
            if (_settings.Style == newStyle && _assets.CurrentStyle == newStyle) return;
            _settings.Style = newStyle;
            _assets.SwitchPack(_settings.Breed, newStyle);
            _petForm.ForceRepaintStyleSwitch();
            SyncMenuChecks();
            SaveSettingsSafe();
            if (_dashboard != null && !_dashboard.IsDisposed)
                _dashboard.RefreshDataView();
        }

        private void TriggerPreview(string kind)
        {
            _scheduler.ClearSnooze();
            _petForm.SetSnoozeHidden(false);
            _petForm.SetFullscreenHidden(false);
            _petForm.ShowNoActivate();

            double timeoutSec = _options.DebugMode ? 25 : _settings.ReminderAutoHideMinutes * 60.0;
            switch (kind)
            {
                case "thirsty":
                    _petForm.TriggerThirstyReminder(true, timeoutSec);
                    break;
                case "dehydrated":
                    _petForm.TriggerDehydratedReminder(true, timeoutSec);
                    break;
                case "sedentary":
                    _petForm.TriggerSedentaryReminder(true, timeoutSec);
                    break;
                case "idle":
                    _petForm.TriggerIdleReset();
                    break;
                case "sleep":
                    _petForm.TriggerSleepTheater(false, true);
                    break;
                case "typing":
                    _petForm.TriggerTypingTheater(true);
                    break;
                case "pet":
                    _petForm.TriggerPetPreview(5.0);
                    break;
                case "dangling":
                    _petForm.TriggerDanglingPreview(3.6);
                    break;
                case "poke_belly":
                    _petForm.TriggerPokeBelly();
                    break;
            }
        }

        private void OnToggleSnooze(object sender, EventArgs e)
        {
            if (_scheduler.IsSnoozed(DateTime.UtcNow))
            {
                _scheduler.ClearSnooze();
                _petForm.SetSnoozeHidden(false);
            }
            else
            {
                _scheduler.SnoozeFor(TimeSpan.FromHours(1));
                _petForm.SetSnoozeHidden(true);
            }
            SyncMenuChecks();
        }

        private void OnToggleAutoStart(object sender, EventArgs e)
        {
            _settings.AutoStart = !_settings.AutoStart;
            if (!_options.NoAutoStart)
                Storage.SetAutoStart(_settings.AutoStart);
            SaveSettingsSafe();
            SyncMenuChecks();
        }

        private void OnSettingsApplied()
        {
            if (!_options.NoAutoStart)
                Storage.SetAutoStart(_settings.AutoStart);

            DayRecord rec = _waterLog.GetOrCreateDay(DateTime.Today, _settings.TargetCups);
            rec.TargetCups = _settings.TargetCups;
            Storage.SaveWaterLog(_waterLog);

            _scheduler.ScheduleNextWaterReminder(_settings, DateTime.UtcNow);
            SaveSettingsSafe();
            _petForm.RefreshAppearanceSettings();
            UpdateTrayTooltip();
            SyncMenuChecks();
        }

        private void OpenDashboard(int tabIndex)
        {
            if (_dashboard == null || _dashboard.IsDisposed)
            {
                _dashboard = new DashboardForm(_settings, _waterLog, _assets, _options.NoAutoStart);
                _dashboard.BreedChangedRequested += SwitchBreed;
                _dashboard.StyleChangedRequested += SwitchStyle;
                _dashboard.SettingsApplied += OnSettingsApplied;
                _dashboard.AdjustCupRequested += AdjustCups;
                _dashboard.PreviewRequested += TriggerPreview;
            }
            _dashboard.RefreshDataView();
            _dashboard.SelectTab(tabIndex);
            if (!_dashboard.Visible) _dashboard.Show();
            if (_dashboard.WindowState == FormWindowState.Minimized) _dashboard.WindowState = FormWindowState.Normal;
            _dashboard.Activate();
            NativeMethods.SetForegroundWindow(_dashboard.Handle);
        }

        private void UpdateTrayTooltip()
        {
            int cups = _waterLog.GetCups(DateTime.Today);
            int target = _settings.TargetCups;
            string tip = string.Format("WaterBuddy · 今日已喝 {0} / {1} 杯", cups, target);
            if (tip.Length > 63) tip = tip.Substring(0, 63);
            _trayIcon.Text = tip;
        }

        private void SaveSettingsSafe()
        {
            Storage.SaveSettings(_settings);
        }

        protected override void ExitThreadCore()
        {
            Cleanup();
            base.ExitThreadCore();
        }

        private void Cleanup()
        {
            if (_disposed) return;
            _disposed = true;
            _logicTimer.Stop();
            _logicTimer.Dispose();
            if (_dashboard != null && !_dashboard.IsDisposed)
            {
                _dashboard.AllowClose();
                _dashboard.Close();
                _dashboard.Dispose();
                _dashboard = null;
            }
            _petForm.Close();
            _petForm.Dispose();
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
            _menu.Dispose();
            _activityMonitor.Dispose();
            _assets.Dispose();
        }
    }
}
