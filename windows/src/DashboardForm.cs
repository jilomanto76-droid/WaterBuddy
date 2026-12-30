using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace WaterBuddy
{
    internal sealed class DashboardForm : Form
    {
        // Warm Siamese kitten palette
        private static readonly Color ColBg = Color.FromArgb(250, 246, 240);
        private static readonly Color ColCard = Color.FromArgb(255, 255, 255);
        private static readonly Color ColCardBorder = Color.FromArgb(234, 224, 213);
        private static readonly Color ColInputBg = Color.FromArgb(250, 247, 242);
        private static readonly Color ColInputBorder = Color.FromArgb(228, 218, 206);
        private static readonly Color ColText = Color.FromArgb(74, 62, 54);
        private static readonly Color ColSubText = Color.FromArgb(136, 118, 105);
        private static readonly Color ColMuted = Color.FromArgb(174, 159, 146);
        private static readonly Color ColAccent = Color.FromArgb(118, 182, 214);
        private static readonly Color ColAccentDark = Color.FromArgb(88, 152, 188);
        private static readonly Color ColAccentSoft = Color.FromArgb(235, 245, 251);
        private static readonly Color ColAccentBorder = Color.FromArgb(202, 226, 241);
        private static readonly Color ColWarmPill = Color.FromArgb(242, 234, 224);
        private static readonly Color ColWarmSoft = Color.FromArgb(247, 242, 235);
        private static readonly Color ColWarmBorder = Color.FromArgb(232, 222, 210);
        private static readonly Color ColRoseSoft = Color.FromArgb(252, 240, 241);
        private static readonly Color ColRoseBorder = Color.FromArgb(238, 208, 212);
        private static readonly Color ColRoseText = Color.FromArgb(178, 104, 114);
        private static readonly Color ColTrack = Color.FromArgb(238, 231, 222);
        private static readonly Color ColError = Color.FromArgb(220, 120, 108);

        // Strictly unified typography table (Microsoft YaHei UI)
        private static readonly Font FontHeader = new Font("Microsoft YaHei UI", 13.5f, FontStyle.Bold, GraphicsUnit.Point);
        private static readonly Font FontSection = new Font("Microsoft YaHei UI", 10.0f, FontStyle.Bold, GraphicsUnit.Point);
        private static readonly Font FontStd = new Font("Microsoft YaHei UI", 9.0f, FontStyle.Regular, GraphicsUnit.Point);
        private static readonly Font FontStdBold = new Font("Microsoft YaHei UI", 9.0f, FontStyle.Bold, GraphicsUnit.Point);
        private static readonly Font FontCaption = new Font("Microsoft YaHei UI", 8.2f, FontStyle.Regular, GraphicsUnit.Point);
        private static readonly Font FontRingBig = new Font("Microsoft YaHei UI", 22.0f, FontStyle.Bold, GraphicsUnit.Point);

        private readonly AppSettings _settings;
        private readonly WaterLogData _waterLog;
        private readonly Assets _assets;
        private readonly bool _noAutoStartFlag;
        private readonly float _scale;
        private bool _allowRealClose;

        // Header
        private PictureBox _avatarBox;
        private SegmentedPill _segStyle;
        private RoundButton _tabRecord;
        private RoundButton _tabSettings;

        // Tab panels
        private Panel _recordPanel;
        private Panel _settingsPanel;

        // Record tab
        private ProgressRingControl _ring;
        private Label _lblStatus;
        private RoundButton _btnMinus;
        private WeeklyChartControl _chart;

        // Settings tab
        private SegmentedPill _segBreed;
        private RoundedTextField _txtGoalMl;
        private RoundedTextField _txtCupMl;
        private PillBadge _badgeTargetCups;
        private SegmentedPill _segSize;
        private ToggleSwitch _tglBubbles;

        private RoundedTextField _txtIntervalMin;
        private RoundedTextField _txtIntervalMax;
        private RoundedTextField _txtSedentary;
        private RoundedTextField _txtAway;
        private RoundedTextField _txtAutoHide;
        private RoundedTextField _txtQuietStart;
        private RoundedTextField _txtQuietEnd;
        private ToggleSwitch _tglAutoStart;

        private RoundButton _btnPrevDangle;
        private RoundButton _btnPrevPoke;
        private Label _lblExclusiveHint;

        private Label _lblSaveHint;
        private Timer _saveHintTimer;
        private bool _syncingControls;

        public event Action<CatBreed> BreedChangedRequested;
        public event Action<PetStyle> StyleChangedRequested;
        public event Action SettingsApplied;
        public event Action<int> AdjustCupRequested;
        public event Action<string> PreviewRequested;

        public DashboardForm(AppSettings settings, WaterLogData waterLog, Assets assets, bool noAutoStartFlag)
        {
            _settings = settings;
            _waterLog = waterLog;
            _assets = assets;
            _noAutoStartFlag = noAutoStartFlag;
            _scale = NativeMethods.GetWindowScale(IntPtr.Zero);

            Text = "WaterBuddy";
            if (_assets.TrayIcon != null) Icon = _assets.TrayIcon;
            BackColor = ColBg;
            ForeColor = ColText;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.None;
            DoubleBuffered = true;
            ClientSize = new Size(S(548), S(678));

            _saveHintTimer = new Timer();
            _saveHintTimer.Interval = 2600;
            _saveHintTimer.Tick += delegate
            {
                _saveHintTimer.Stop();
                if (_lblSaveHint != null) _lblSaveHint.Text = "";
            };

            BuildUi();
            SyncControlsFromSettings();
            RefreshDataView();
            SwitchTab(0);
        }

        private int S(int px) { return (int)Math.Round(px * _scale); }

        public void AllowClose() { _allowRealClose = true; }

        public void RefreshDataView()
        {
            int targetCups = _settings.TargetCups;
            int todayCups = _waterLog.GetCups(DateTime.Today);

            if (_ring != null)
            {
                _ring.Cups = todayCups;
                _ring.TargetCups = targetCups;
                _ring.Invalidate();
            }
            if (_lblStatus != null)
            {
                if (todayCups <= 0)
                    _lblStatus.Text = "今天还没开喝喵，快喝第一杯吧~";
                else if (todayCups < targetCups)
                    _lblStatus.Text = string.Format("再喝 {0} 杯就达标啦，继续加油喵！", targetCups - todayCups);
                else if (todayCups == targetCups)
                    _lblStatus.Text = "今日喝水目标达成！小猫超开心~";
                else
                    _lblStatus.Text = "超额完成啦，真是水润好主人喵！";
            }
            if (_btnMinus != null)
            {
                _btnMinus.Enabled = todayCups > 0;
                _btnMinus.Invalidate();
            }
            if (_chart != null)
            {
                _chart.UpdateData(_waterLog, targetCups);
            }
            RefreshAvatarAndStyleState();
        }

        public void SelectTab(int index) { SwitchTab(index); }

        public void RefreshBreedIcon()
        {
            if (_assets.TrayIcon != null) Icon = _assets.TrayIcon;
        }

        private void RefreshAvatarAndStyleState()
        {
            if (_avatarBox != null) _avatarBox.Invalidate();
            bool isA = _settings.Style == PetStyle.StyleA;
            bool hasA = _assets.IsStyleAvailable(_settings.Breed, PetStyle.StyleA);
            bool hasB = _assets.IsStyleAvailable(_settings.Breed, PetStyle.StyleB);
            _syncingControls = true;
            if (_segStyle != null)
            {
                _segStyle.SetSegmentEnabled(0, hasA);
                _segStyle.SetSegmentEnabled(1, hasB);
                _segStyle.SelectedIndex = isA ? 0 : 1;
            }
            if (_segBreed != null)
            {
                int bIdx = _assets.AvailableBreeds.IndexOf(_settings.Breed);
                if (bIdx >= 0) _segBreed.SelectedIndex = bIdx;
            }
            _syncingControls = false;

            if (_btnPrevDangle != null) { _btnPrevDangle.Enabled = isA; _btnPrevDangle.Invalidate(); }
            if (_btnPrevPoke != null) { _btnPrevPoke.Enabled = isA; _btnPrevPoke.Invalidate(); }
            if (_lblExclusiveHint != null)
            {
                _lblExclusiveHint.Text = isA ? "拖拽拎起 / 点肚子互动" : "仅软萌绘本风可用";
            }
        }

        private void BuildUi()
        {
            // === Header ===
            Panel header = new Panel();
            header.Bounds = new Rectangle(S(20), S(16), S(508), S(62));
            header.BackColor = ColBg;
            Controls.Add(header);

            _avatarBox = new PictureBox();
            _avatarBox.Bounds = new Rectangle(0, S(3), S(54), S(54));
            _avatarBox.BackColor = Color.Transparent;
            _avatarBox.Paint += OnAvatarPaint;
            header.Controls.Add(_avatarBox);

            Label lblTitle = new Label();
            lblTitle.Text = "WaterBuddy";
            lblTitle.Font = FontHeader;
            lblTitle.ForeColor = ColText;
            lblTitle.BackColor = ColBg;
            lblTitle.AutoSize = true;
            lblTitle.Location = new Point(S(64), S(6));
            header.Controls.Add(lblTitle);

            Label lblSub = new Label();
            lblSub.Text = "喝水与活动小管家 · 轻柔陪伴";
            lblSub.Font = FontCaption;
            lblSub.ForeColor = ColSubText;
            lblSub.BackColor = ColBg;
            lblSub.AutoSize = true;
            lblSub.Location = new Point(S(65), S(34));
            header.Controls.Add(lblSub);

            _segStyle = new SegmentedPill(new string[] { "软萌绘本风", "写实真猫风" }, _scale);
            _segStyle.Bounds = new Rectangle(S(304), S(14), S(204), S(34));
            _segStyle.Font = FontStdBold;
            _segStyle.TrackColor = ColWarmPill;
            _segStyle.HostBackColor = ColBg;
            _segStyle.SelectedIndexChanged += delegate
            {
                if (_syncingControls) return;
                OnPickStyle(_segStyle.SelectedIndex == 1 ? PetStyle.StyleB : PetStyle.StyleA);
            };
            header.Controls.Add(_segStyle);

            // === Sub-tabs ===
            _tabRecord = new RoundButton("喝水记录", true, _scale);
            _tabRecord.Bounds = new Rectangle(S(20), S(86), S(104), S(34));
            _tabRecord.Font = FontStdBold;
            _tabRecord.CornerRadius = S(17);
            _tabRecord.ActiveBg = ColText;
            _tabRecord.ActiveHoverBg = Color.FromArgb(92, 78, 68);
            _tabRecord.ActiveFg = Color.White;
            _tabRecord.InactiveBg = ColWarmPill;
            _tabRecord.InactiveFg = ColSubText;
            _tabRecord.Click += delegate { SwitchTab(0); };
            Controls.Add(_tabRecord);

            _tabSettings = new RoundButton("设置与预览", false, _scale);
            _tabSettings.Bounds = new Rectangle(S(132), S(86), S(114), S(34));
            _tabSettings.Font = FontStdBold;
            _tabSettings.CornerRadius = S(17);
            _tabSettings.ActiveBg = ColText;
            _tabSettings.ActiveHoverBg = Color.FromArgb(92, 78, 68);
            _tabSettings.ActiveFg = Color.White;
            _tabSettings.InactiveBg = ColWarmPill;
            _tabSettings.InactiveFg = ColSubText;
            _tabSettings.Click += delegate { SwitchTab(1); };
            Controls.Add(_tabSettings);

            // === Tab Panels ===
            _recordPanel = BuildRecordPanel();
            _recordPanel.Bounds = new Rectangle(S(20), S(130), S(508), S(532));
            Controls.Add(_recordPanel);

            _settingsPanel = BuildSettingsPanel();
            _settingsPanel.Bounds = new Rectangle(S(20), S(130), S(508), S(532));
            Controls.Add(_settingsPanel);
        }

        private Panel BuildRecordPanel()
        {
            Panel p = new Panel();
            p.BackColor = ColBg;

            // Hero Card (Ring + Buttons, NO ml shown!)
            CardPanel hero = new CardPanel(_scale);
            hero.Bounds = new Rectangle(0, 0, S(508), S(226));
            p.Controls.Add(hero);

            _ring = new ProgressRingControl(_scale);
            _ring.Bounds = new Rectangle(S(28), S(30), S(166), S(166));
            hero.Controls.Add(_ring);

            Label lblTodayHeading = new Label();
            lblTodayHeading.Text = "今日喝水进度";
            lblTodayHeading.Font = FontSection;
            lblTodayHeading.ForeColor = ColSubText;
            lblTodayHeading.BackColor = ColCard;
            lblTodayHeading.AutoSize = true;
            lblTodayHeading.Location = new Point(S(220), S(40));
            hero.Controls.Add(lblTodayHeading);

            _lblStatus = new Label();
            _lblStatus.Font = FontStd;
            _lblStatus.ForeColor = ColText;
            _lblStatus.BackColor = ColCard;
            _lblStatus.Bounds = new Rectangle(S(220), S(68), S(264), S(26));
            hero.Controls.Add(_lblStatus);

            RoundButton btnPlus = new RoundButton("喝了一杯  (+1 杯)", true, _scale);
            btnPlus.Bounds = new Rectangle(S(220), S(104), S(262), S(42));
            btnPlus.Font = FontStdBold;
            btnPlus.CornerRadius = S(13);
            btnPlus.ActiveBg = ColAccent;
            btnPlus.ActiveHoverBg = ColAccentDark;
            btnPlus.ActiveFg = Color.White;
            btnPlus.Click += delegate
            {
                Action<int> h = AdjustCupRequested;
                if (h != null) h(1);
            };
            hero.Controls.Add(btnPlus);

            _btnMinus = new RoundButton("减一杯  (-1 杯)", false, _scale);
            _btnMinus.Bounds = new Rectangle(S(220), S(156), S(130), S(34));
            _btnMinus.Font = FontStd;
            _btnMinus.CornerRadius = S(11);
            _btnMinus.InactiveBg = ColWarmSoft;
            _btnMinus.InactiveFg = ColSubText;
            _btnMinus.BorderColor = ColCardBorder;
            _btnMinus.Click += delegate
            {
                Action<int> h = AdjustCupRequested;
                if (h != null) h(-1);
            };
            hero.Controls.Add(_btnMinus);

            Label lblTip = new Label();
            lblTip.Text = "点提醒小猫倒水\r\n也会自动 +1 杯";
            lblTip.Font = FontCaption;
            lblTip.ForeColor = ColMuted;
            lblTip.BackColor = ColCard;
            lblTip.Bounds = new Rectangle(S(362), S(157), S(124), S(34));
            hero.Controls.Add(lblTip);

            // 7-day chart card
            CardPanel chartCard = new CardPanel(_scale);
            chartCard.Bounds = new Rectangle(0, S(240), S(508), S(284));
            p.Controls.Add(chartCard);

            Label lblChartTitle = new Label();
            lblChartTitle.Text = "最近 7 天喝水杯数";
            lblChartTitle.Font = FontSection;
            lblChartTitle.ForeColor = ColText;
            lblChartTitle.BackColor = ColCard;
            lblChartTitle.AutoSize = true;
            lblChartTitle.Location = new Point(S(20), S(16));
            chartCard.Controls.Add(lblChartTitle);

            Label lblChartHint = new Label();
            lblChartHint.Text = "虚线为每日目标杯数";
            lblChartHint.Font = FontCaption;
            lblChartHint.ForeColor = ColMuted;
            lblChartHint.BackColor = ColCard;
            lblChartHint.AutoSize = true;
            lblChartHint.Location = new Point(S(374), S(18));
            chartCard.Controls.Add(lblChartHint);

            _chart = new WeeklyChartControl(_scale);
            _chart.Bounds = new Rectangle(S(16), S(50), S(476), S(218));
            chartCard.Controls.Add(_chart);

            return p;
        }

        private Panel BuildSettingsPanel()
        {
            Panel p = new Panel();
            p.BackColor = ColBg;

            // === Card 1: 饮水目标与小猫外观 (3 clean rows including breed selector) ===
            CardPanel card1 = new CardPanel(_scale);
            card1.Bounds = new Rectangle(0, 0, S(508), S(160));
            p.Controls.Add(card1);

            AddSectionTitle(card1, "饮水目标与小猫外观", 18, 12);

            // Row 1: Breed selector (dynamically displays embedded breeds!)
            AddFieldLabel(card1, "猫咪品种", 18, 47);
            string[] breedLabels = new string[_assets.AvailableBreeds.Count];
            for (int i = 0; i < _assets.AvailableBreeds.Count; i++)
            {
                breedLabels[i] = Assets.GetBreedDisplayName(_assets.AvailableBreeds[i]);
            }
            _segBreed = new SegmentedPill(breedLabels, _scale);
            int breedPillW = Math.Max(160, breedLabels.Length * 92);
            _segBreed.Bounds = new Rectangle(S(80), S(41), S(breedPillW), S(30));
            _segBreed.Font = FontStdBold;
            _segBreed.TrackColor = ColWarmPill;
            _segBreed.HostBackColor = ColCard;
            _segBreed.SelectedIndexChanged += delegate
            {
                if (_syncingControls) return;
                int idx = _segBreed.SelectedIndex;
                if (idx >= 0 && idx < _assets.AvailableBreeds.Count)
                {
                    Action<CatBreed> h = BreedChangedRequested;
                    if (h != null) h(_assets.AvailableBreeds[idx]);
                }
            };
            card1.Controls.Add(_segBreed);

            // Row 2: Daily ml goal & per-cup ml
            AddFieldLabel(card1, "每日目标", 18, 86);
            _txtGoalMl = CreateField(80, 80, 68, 30, 4);
            _txtGoalMl.TextChanged += OnGoalTextChanged;
            card1.Controls.Add(_txtGoalMl);
            AddCaptionLabel(card1, "ml", 154, 87);

            AddFieldLabel(card1, "每杯容量", 190, 86);
            _txtCupMl = CreateField(252, 80, 62, 30, 4);
            _txtCupMl.TextChanged += OnGoalTextChanged;
            card1.Controls.Add(_txtCupMl);
            AddCaptionLabel(card1, "ml", 320, 87);

            _badgeTargetCups = new PillBadge("每天目标 5 杯", _scale);
            _badgeTargetCups.Bounds = new Rectangle(S(364), S(80), S(126), S(30));
            _badgeTargetCups.Font = FontStdBold;
            _badgeTargetCups.BgColor = ColAccentSoft;
            _badgeTargetCups.FgColor = ColAccentDark;
            _badgeTargetCups.BorderColor = ColAccentBorder;
            card1.Controls.Add(_badgeTargetCups);

            // Row 3: Size & Bubbles
            AddFieldLabel(card1, "小猫尺寸", 18, 125);
            _segSize = new SegmentedPill(new string[] { "小", "中", "大" }, _scale);
            _segSize.Bounds = new Rectangle(S(80), S(119), S(156), S(30));
            _segSize.Font = FontStdBold;
            _segSize.TrackColor = ColWarmPill;
            _segSize.HostBackColor = ColCard;
            card1.Controls.Add(_segSize);

            AddFieldLabel(card1, "显示气泡", 374, 125);
            _tglBubbles = new ToggleSwitch(_scale);
            _tglBubbles.Bounds = new Rectangle(S(446), S(122), S(44), S(24));
            _tglBubbles.HostBackColor = ColCard;
            card1.Controls.Add(_tglBubbles);

            // === Card 2: 提醒与安静时段 (random interval!) ===
            CardPanel card2 = new CardPanel(_scale);
            card2.Bounds = new Rectangle(0, S(172), S(508), S(156));
            p.Controls.Add(card2);

            AddSectionTitle(card2, "提醒与安静时段", 18, 12);

            // Row 1: Random water interval
            AddFieldLabel(card2, "喝水提醒", 18, 47);
            AddFieldLabel(card2, "每", 82, 47);
            _txtIntervalMin = CreateField(104, 41, 56, 30, 3);
            card2.Controls.Add(_txtIntervalMin);
            AddFieldLabel(card2, "至", 168, 47);
            _txtIntervalMax = CreateField(192, 41, 56, 30, 3);
            card2.Controls.Add(_txtIntervalMax);
            AddFieldLabel(card2, "分钟随机提醒", 258, 47);

            // Row 2: Sedentary / Away / Auto-hide
            AddFieldLabel(card2, "久坐阈值", 18, 86);
            _txtSedentary = CreateField(80, 80, 50, 30, 3);
            card2.Controls.Add(_txtSedentary);
            AddCaptionLabel(card2, "分钟", 136, 87);

            AddFieldLabel(card2, "离开清零", 184, 86);
            _txtAway = CreateField(246, 80, 50, 30, 3);
            card2.Controls.Add(_txtAway);
            AddCaptionLabel(card2, "分钟", 302, 87);

            AddFieldLabel(card2, "自动收起", 348, 86);
            _txtAutoHide = CreateField(410, 80, 46, 30, 2);
            card2.Controls.Add(_txtAutoHide);
            AddCaptionLabel(card2, "分钟", 462, 87);

            // Row 3: Quiet hours & Autostart
            AddFieldLabel(card2, "免打扰", 18, 123);
            _txtQuietStart = CreateField(80, 117, 68, 30, 5);
            card2.Controls.Add(_txtQuietStart);
            AddCaptionLabel(card2, "至", 155, 124);
            _txtQuietEnd = CreateField(178, 117, 68, 30, 5);
            card2.Controls.Add(_txtQuietEnd);

            if (_noAutoStartFlag)
            {
                AddCaptionLabel(card2, "(本次跳过写入)", 286, 124);
            }

            AddFieldLabel(card2, "开机自启", 374, 123);
            _tglAutoStart = new ToggleSwitch(_scale);
            _tglAutoStart.Bounds = new Rectangle(S(446), S(120), S(44), S(24));
            _tglAutoStart.HostBackColor = ColCard;
            card2.Controls.Add(_tglAutoStart);

            // === Card 3: 即时动画预览 (3 clean rows) ===
            CardPanel card3 = new CardPanel(_scale);
            card3.Bounds = new Rectangle(0, S(340), S(508), S(142));
            p.Controls.Add(card3);

            AddSectionTitle(card3, "即时动画预览", 18, 11);

            AddCaptionLabel(card3, "提醒互动", 18, 43);
            RoundButton pWater = CreatePreviewPill("喝水提醒", 82, 37, 128, 0);
            pWater.Click += delegate { FirePreview("thirsty"); };
            card3.Controls.Add(pWater);

            RoundButton pDehydrated = CreatePreviewPill("快渴死彩蛋", 222, 37, 128, 0);
            pDehydrated.Click += delegate { FirePreview("dehydrated"); };
            card3.Controls.Add(pDehydrated);

            RoundButton pSedentary = CreatePreviewPill("久坐提醒", 362, 37, 128, 0);
            pSedentary.Click += delegate { FirePreview("sedentary"); };
            card3.Controls.Add(pSedentary);

            AddCaptionLabel(card3, "日常动作", 18, 78);
            RoundButton pIdle = CreatePreviewPill("乖乖坐姿", 82, 72, 94, 1);
            pIdle.Click += delegate { FirePreview("idle"); };
            card3.Controls.Add(pIdle);

            RoundButton pSleep = CreatePreviewPill("趴着打盹", 187, 72, 94, 1);
            pSleep.Click += delegate { FirePreview("sleep"); };
            card3.Controls.Add(pSleep);

            RoundButton pTyping = CreatePreviewPill("敲小键盘", 292, 72, 94, 1);
            pTyping.Click += delegate { FirePreview("typing"); };
            card3.Controls.Add(pTyping);

            RoundButton pPet = CreatePreviewPill("抚摸眯眼", 396, 72, 94, 1);
            pPet.Click += delegate { FirePreview("pet"); };
            card3.Controls.Add(pPet);

            AddCaptionLabel(card3, "绘本专属", 18, 113);
            _btnPrevDangle = CreatePreviewPill("拎后颈皮", 82, 107, 102, 2);
            _btnPrevDangle.Click += delegate { FirePreview("dangling"); };
            card3.Controls.Add(_btnPrevDangle);

            _btnPrevPoke = CreatePreviewPill("戳肚子", 196, 107, 102, 2);
            _btnPrevPoke.Click += delegate { FirePreview("poke_belly"); };
            card3.Controls.Add(_btnPrevPoke);

            _lblExclusiveHint = new Label();
            _lblExclusiveHint.Font = FontCaption;
            _lblExclusiveHint.ForeColor = ColMuted;
            _lblExclusiveHint.BackColor = ColCard;
            _lblExclusiveHint.AutoSize = true;
            _lblExclusiveHint.Location = new Point(S(310), S(114));
            card3.Controls.Add(_lblExclusiveHint);

            // === Bottom Save Bar ===
            _lblSaveHint = new Label();
            _lblSaveHint.Font = FontStd;
            _lblSaveHint.ForeColor = Color.FromArgb(88, 146, 104);
            _lblSaveHint.BackColor = ColBg;
            _lblSaveHint.Bounds = new Rectangle(S(6), S(498), S(350), S(24));
            p.Controls.Add(_lblSaveHint);

            RoundButton btnSave = new RoundButton("保存设置", true, _scale);
            btnSave.Bounds = new Rectangle(S(366), S(492), S(142), S(36));
            btnSave.Font = FontStdBold;
            btnSave.CornerRadius = S(12);
            btnSave.ActiveBg = ColAccent;
            btnSave.ActiveHoverBg = ColAccentDark;
            btnSave.ActiveFg = Color.White;
            btnSave.Click += OnSaveClicked;
            p.Controls.Add(btnSave);

            return p;
        }

        private void AddSectionTitle(Control parent, string text, int x, int y)
        {
            Label lbl = new Label();
            lbl.Text = text;
            lbl.Font = FontSection;
            lbl.ForeColor = ColText;
            lbl.BackColor = ColCard;
            lbl.AutoSize = true;
            lbl.Location = new Point(S(x), S(y));
            parent.Controls.Add(lbl);
        }

        private void AddFieldLabel(Control parent, string text, int x, int y)
        {
            Label lbl = new Label();
            lbl.Text = text;
            lbl.Font = FontStd;
            lbl.ForeColor = ColSubText;
            lbl.BackColor = ColCard;
            lbl.AutoSize = true;
            lbl.Location = new Point(S(x), S(y));
            parent.Controls.Add(lbl);
        }

        private void AddCaptionLabel(Control parent, string text, int x, int y)
        {
            Label lbl = new Label();
            lbl.Text = text;
            lbl.Font = FontCaption;
            lbl.ForeColor = ColMuted;
            lbl.BackColor = ColCard;
            lbl.AutoSize = true;
            lbl.Location = new Point(S(x), S(y));
            parent.Controls.Add(lbl);
        }

        private RoundedTextField CreateField(int x, int y, int w, int h, int maxLen)
        {
            RoundedTextField tf = new RoundedTextField(_scale);
            tf.Bounds = new Rectangle(S(x), S(y), S(w), S(h));
            tf.Font = FontStd;
            tf.MaxLength = maxLen;
            tf.HostBackColor = ColCard;
            return tf;
        }

        // tone: 0 = ice-blue reminder, 1 = warm cream daily, 2 = soft rose Style-A exclusive
        private RoundButton CreatePreviewPill(string text, int x, int y, int w, int tone)
        {
            RoundButton b = new RoundButton(text, false, _scale);
            b.Bounds = new Rectangle(S(x), S(y), S(w), S(28));
            b.Font = FontStd;
            b.CornerRadius = S(14);
            if (tone == 0)
            {
                b.InactiveBg = ColAccentSoft;
                b.InactiveFg = ColAccentDark;
                b.BorderColor = ColAccentBorder;
            }
            else if (tone == 2)
            {
                b.InactiveBg = ColRoseSoft;
                b.InactiveFg = ColRoseText;
                b.BorderColor = ColRoseBorder;
            }
            else
            {
                b.InactiveBg = ColWarmSoft;
                b.InactiveFg = ColText;
                b.BorderColor = ColWarmBorder;
            }
            return b;
        }

        private void SyncControlsFromSettings()
        {
            _syncingControls = true;
            try
            {
                _txtGoalMl.FieldText = _settings.DailyGoalMl.ToString();
                _txtCupMl.FieldText = _settings.CupSizeMl.ToString();
                UpdateComputedCupsLabel();

                _segStyle.SelectedIndex = _settings.Style == PetStyle.StyleB ? 1 : 0;

                if (_settings.PetSizePx <= 128) _segSize.SelectedIndex = 0;
                else if (_settings.PetSizePx >= 200) _segSize.SelectedIndex = 2;
                else _segSize.SelectedIndex = 1;

                _tglBubbles.Checked = _settings.ShowBubbles;

                _txtIntervalMin.FieldText = _settings.WaterIntervalMinMinutes.ToString();
                _txtIntervalMax.FieldText = _settings.WaterIntervalMaxMinutes.ToString();
                _txtSedentary.FieldText = _settings.SedentaryMinutes.ToString();
                _txtAway.FieldText = _settings.AwayResetMinutes.ToString();
                _txtAutoHide.FieldText = _settings.ReminderAutoHideMinutes.ToString();

                _txtQuietStart.FieldText = _settings.QuietStart;
                _txtQuietEnd.FieldText = _settings.QuietEnd;
                _tglAutoStart.Checked = _settings.AutoStart;

                ClearAllErrors();
            }
            finally
            {
                _syncingControls = false;
            }
        }

        private void ClearAllErrors()
        {
            _txtGoalMl.SetError(false);
            _txtCupMl.SetError(false);
            _txtIntervalMin.SetError(false);
            _txtIntervalMax.SetError(false);
            _txtSedentary.SetError(false);
            _txtAway.SetError(false);
            _txtAutoHide.SetError(false);
            _txtQuietStart.SetError(false);
            _txtQuietEnd.SetError(false);
        }

        private void OnGoalTextChanged(object sender, EventArgs e)
        {
            if (_syncingControls) return;
            UpdateComputedCupsLabel();
        }

        private void UpdateComputedCupsLabel()
        {
            int goal, cup;
            if (!int.TryParse(_txtGoalMl.FieldText.Trim(), out goal) || goal <= 0 ||
                !int.TryParse(_txtCupMl.FieldText.Trim(), out cup) || cup <= 0)
            {
                _badgeTargetCups.Text = "目标待填写";
                _badgeTargetCups.Invalidate();
                return;
            }
            goal = Math.Max(500, Math.Min(6000, goal));
            cup = Math.Max(100, Math.Min(1500, cup));
            int cups = Math.Max(1, (goal + cup - 1) / cup);
            _badgeTargetCups.Text = string.Format("每天目标 {0} 杯", cups);
            _badgeTargetCups.Invalidate();
        }

        private void OnPickStyle(PetStyle style)
        {
            Action<PetStyle> h = StyleChangedRequested;
            if (h != null) h(style);
            RefreshAvatarAndStyleState();
        }

        private void FirePreview(string kind)
        {
            Action<string> h = PreviewRequested;
            if (h != null) h(kind);
        }

        private static bool TryParseIntRange(RoundedTextField tf, int min, int max, out int val)
        {
            val = 0;
            bool ok = int.TryParse(tf.FieldText.Trim(), out val) && val >= min && val <= max;
            tf.SetError(!ok);
            return ok;
        }

        private static bool TryParseTimeField(RoundedTextField tf, out string normalized)
        {
            normalized = "";
            TimeSpan ts;
            bool ok = AppSettings.TryParseTime(tf.FieldText.Trim(), out ts);
            tf.SetError(!ok);
            if (ok) normalized = string.Format("{0:D2}:{1:D2}", ts.Hours, ts.Minutes);
            return ok;
        }

        private void ShowSaveHint(string msg, bool isError)
        {
            _lblSaveHint.ForeColor = isError ? ColError : Color.FromArgb(88, 146, 104);
            _lblSaveHint.Text = msg;
            _saveHintTimer.Stop();
            _saveHintTimer.Start();
        }

        private void OnSaveClicked(object sender, EventArgs e)
        {
            ClearAllErrors();

            int goalMl, cupMl, intMin, intMax, sedMin, awayMin, hideMin;
            string qStart, qEnd;

            bool ok = true;
            if (!TryParseIntRange(_txtGoalMl, 500, 6000, out goalMl)) ok = false;
            if (!TryParseIntRange(_txtCupMl, 100, 1500, out cupMl)) ok = false;
            bool minOk = TryParseIntRange(_txtIntervalMin, 5, 360, out intMin);
            bool maxOk = TryParseIntRange(_txtIntervalMax, 5, 360, out intMax);
            if (!minOk || !maxOk) ok = false;
            if (minOk && maxOk && intMin > intMax)
            {
                _txtIntervalMin.SetError(true);
                _txtIntervalMax.SetError(true);
                ShowSaveHint("喝水间隔最小值不能大于最大值哦", true);
                return;
            }
            if (!TryParseIntRange(_txtSedentary, 15, 180, out sedMin)) ok = false;
            if (!TryParseIntRange(_txtAway, 3, 60, out awayMin)) ok = false;
            if (!TryParseIntRange(_txtAutoHide, 1, 15, out hideMin)) ok = false;
            if (!TryParseTimeField(_txtQuietStart, out qStart)) ok = false;
            if (!TryParseTimeField(_txtQuietEnd, out qEnd)) ok = false;

            if (!ok)
            {
                ShowSaveHint("请检查标红项（间隔 5–360 分钟，时间如 23:30）", true);
                return;
            }

            _settings.DailyGoalMl = goalMl;
            _settings.CupSizeMl = cupMl;
            _settings.PetSizePx = _segSize.SelectedIndex == 0 ? 128 : (_segSize.SelectedIndex == 2 ? 200 : 164);
            _settings.ShowBubbles = _tglBubbles.Checked;
            _settings.WaterIntervalMinMinutes = intMin;
            _settings.WaterIntervalMaxMinutes = intMax;
            _settings.SedentaryMinutes = sedMin;
            _settings.AwayResetMinutes = awayMin;
            _settings.ReminderAutoHideMinutes = hideMin;
            _settings.QuietStart = qStart;
            _settings.QuietEnd = qEnd;
            _settings.AutoStart = _tglAutoStart.Checked;
            _settings.Sanitize();

            SyncControlsFromSettings();

            Action h = SettingsApplied;
            if (h != null) h();

            RefreshDataView();
            ShowSaveHint("✓ 设置已保存并立即生效", false);
        }

        private void SwitchTab(int index)
        {
            bool rec = index == 0;
            _recordPanel.Visible = rec;
            _settingsPanel.Visible = !rec;
            _tabRecord.IsActive = rec;
            _tabSettings.IsActive = !rec;
            _tabRecord.Invalidate();
            _tabSettings.Invalidate();
            if (rec) RefreshDataView();
        }

        private void OnAvatarPaint(object sender, PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            int w = _avatarBox.Width - 2;
            int h = _avatarBox.Height - 2;
            using (SolidBrush bg = new SolidBrush(Color.White)) g.FillEllipse(bg, 1, 1, w, h);
            Bitmap idle = _assets.GetPose(PoseId.Idle);
            if (idle != null)
            {
                using (GraphicsPath clip = new GraphicsPath())
                {
                    clip.AddEllipse(1, 1, w, h);
                    g.SetClip(clip);
                    Rectangle src = new Rectangle((int)(idle.Width * 0.16f), (int)(idle.Height * 0.04f), (int)(idle.Width * 0.72f), (int)(idle.Height * 0.68f));
                    g.DrawImage(idle, new Rectangle(1, 1, w, h), src, GraphicsUnit.Pixel);
                    g.ResetClip();
                }
            }
            using (Pen ring = new Pen(ColCardBorder, Math.Max(1.2f, 1.5f * _scale))) g.DrawEllipse(ring, 1, 1, w, h);
        }

        internal static GraphicsPath RoundRect(Rectangle r, int radius)
        {
            GraphicsPath p = new GraphicsPath();
            int d = radius * 2;
            if (d > r.Width) d = r.Width;
            if (d > r.Height) d = r.Height;
            if (d <= 0) { p.AddRectangle(r); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (!_allowRealClose && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                Hide();
                return;
            }
            base.OnFormClosing(e);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _saveHintTimer.Stop();
                _saveHintTimer.Dispose();
            }
            base.Dispose(disposing);
        }

        // === Custom modern owner-drawn controls ===

        private sealed class CardPanel : Panel
        {
            private readonly float _scale;
            public CardPanel(float scale)
            {
                _scale = scale;
                BackColor = ColBg;
                DoubleBuffered = true;
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
                using (GraphicsPath p = RoundRect(r, (int)Math.Round(16 * _scale)))
                {
                    using (SolidBrush b = new SolidBrush(ColCard)) e.Graphics.FillPath(b, p);
                    using (Pen pen = new Pen(ColCardBorder, 1.0f)) e.Graphics.DrawPath(pen, p);
                }
            }
        }

        private sealed class PillBadge : Control
        {
            private readonly float _scale;
            public Color BgColor = ColAccentSoft;
            public Color FgColor = ColAccentDark;
            public Color BorderColor = ColAccentBorder;

            public PillBadge(string text, float scale)
            {
                Text = text;
                _scale = scale;
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
                BackColor = ColCard;
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(ColCard);
                Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
                using (GraphicsPath p = RoundRect(r, Math.Min(Height / 2, (int)Math.Round(15 * _scale))))
                {
                    using (SolidBrush b = new SolidBrush(BgColor)) g.FillPath(b, p);
                    if (BorderColor != Color.Transparent) using (Pen pen = new Pen(BorderColor, 1.0f)) g.DrawPath(pen, p);
                }
                using (SolidBrush fb = new SolidBrush(FgColor))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.DrawString(Text, Font, fb, new RectangleF(0, 0.5f, Width, Height), sf);
                }
            }
        }

        private sealed class RoundedTextField : Control
        {
            private readonly float _scale;
            private readonly TextBox _tb;
            private bool _focused;
            private bool _hasError;
            public Color HostBackColor = ColCard;

            public string FieldText { get { return _tb.Text; } set { _tb.Text = value ?? ""; } }
            public int MaxLength { get { return _tb.MaxLength; } set { _tb.MaxLength = value; } }
            public new event EventHandler TextChanged;

            public RoundedTextField(float scale)
            {
                _scale = scale;
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
                BackColor = ColCard;
                Cursor = Cursors.IBeam;

                _tb = new TextBox();
                _tb.BorderStyle = BorderStyle.None;
                _tb.TextAlign = HorizontalAlignment.Center;
                _tb.BackColor = ColInputBg;
                _tb.ForeColor = ColText;
                _tb.Font = FontStd;
                _tb.GotFocus += delegate { _focused = true; SyncColors(); Invalidate(); };
                _tb.LostFocus += delegate { _focused = false; SyncColors(); Invalidate(); };
                _tb.TextChanged += delegate
                {
                    if (_hasError) { _hasError = false; Invalidate(); }
                    EventHandler h = TextChanged;
                    if (h != null) h(this, EventArgs.Empty);
                };
                Controls.Add(_tb);
                LayoutTextBox();
            }

            public void SetError(bool hasError)
            {
                if (_hasError == hasError) return;
                _hasError = hasError;
                Invalidate();
            }

            protected override void OnFontChanged(EventArgs e)
            {
                base.OnFontChanged(e);
                if (_tb != null) { _tb.Font = Font; LayoutTextBox(); }
            }

            protected override void OnResize(EventArgs e) { base.OnResize(e); LayoutTextBox(); }

            protected override void OnEnabledChanged(EventArgs e)
            {
                base.OnEnabledChanged(e);
                if (_tb != null) { _tb.Enabled = Enabled; SyncColors(); }
                Cursor = Enabled ? Cursors.IBeam : Cursors.Default;
                Invalidate();
            }

            protected override void OnMouseDown(MouseEventArgs e)
            {
                base.OnMouseDown(e);
                if (Enabled && _tb != null) _tb.Focus();
            }

            private void LayoutTextBox()
            {
                if (_tb == null) return;
                int padX = Math.Max(4, (int)Math.Round(7 * _scale));
                int tbH = _tb.PreferredHeight;
                int y = Math.Max(2, (Height - tbH) / 2);
                _tb.Bounds = new Rectangle(padX, y, Math.Max(10, Width - padX * 2), tbH);
            }

            private void SyncColors()
            {
                if (_tb == null) return;
                if (!Enabled) { _tb.BackColor = Color.FromArgb(245, 241, 236); _tb.ForeColor = Color.FromArgb(190, 179, 168); }
                else { _tb.BackColor = _focused ? Color.White : ColInputBg; _tb.ForeColor = ColText; }
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(HostBackColor);
                Color fill = !Enabled ? Color.FromArgb(245, 241, 236) : (_focused ? Color.White : ColInputBg);
                Color border = _hasError ? ColError : (_focused ? ColAccent : ColInputBorder);
                float bw = (_focused || _hasError) ? 1.4f : 1.0f;
                Rectangle r = new Rectangle(1, 1, Width - 3, Height - 3);
                using (GraphicsPath p = RoundRect(r, (int)Math.Round(10 * _scale)))
                {
                    using (SolidBrush b = new SolidBrush(fill)) g.FillPath(b, p);
                    using (Pen pen = new Pen(border, bw)) g.DrawPath(pen, p);
                }
            }
        }

        private sealed class SegmentedPill : Control
        {
            private readonly float _scale;
            private readonly string[] _items;
            private readonly bool[] _itemEnabled;
            private int _selectedIndex;
            private int _hoverIndex = -1;
            public Color TrackColor = ColWarmPill;
            public Color HostBackColor = ColCard;

            public int SelectedIndex
            {
                get { return _selectedIndex; }
                set
                {
                    if (value < 0) value = 0;
                    if (value >= _items.Length) value = _items.Length - 1;
                    if (_selectedIndex == value) return;
                    _selectedIndex = value;
                    Invalidate();
                    EventHandler h = SelectedIndexChanged;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }

            public event EventHandler SelectedIndexChanged;

            public SegmentedPill(string[] items, float scale)
            {
                _items = items ?? new string[0];
                _itemEnabled = new bool[_items.Length];
                for (int i = 0; i < _itemEnabled.Length; i++) _itemEnabled[i] = true;
                _scale = scale;
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
                Cursor = Cursors.Hand;
            }

            public void SetSegmentEnabled(int index, bool enabled)
            {
                if (index < 0 || index >= _itemEnabled.Length) return;
                if (_itemEnabled[index] == enabled) return;
                _itemEnabled[index] = enabled;
                Invalidate();
            }

            protected override void OnMouseMove(MouseEventArgs e)
            {
                int idx = HitSegment(e.X);
                bool canHover = idx >= 0 && idx < _itemEnabled.Length && _itemEnabled[idx];
                Cursor = canHover ? Cursors.Hand : Cursors.Default;
                int nextHover = canHover ? idx : -1;
                if (nextHover != _hoverIndex) { _hoverIndex = nextHover; Invalidate(); }
                base.OnMouseMove(e);
            }

            protected override void OnMouseLeave(EventArgs e)
            {
                if (_hoverIndex != -1) { _hoverIndex = -1; Invalidate(); }
                base.OnMouseLeave(e);
            }

            protected override void OnMouseDown(MouseEventArgs e)
            {
                if (e.Button == MouseButtons.Left)
                {
                    int idx = HitSegment(e.X);
                    if (idx >= 0 && idx < _items.Length && _itemEnabled[idx]) SelectedIndex = idx;
                }
                base.OnMouseDown(e);
            }

            private int HitSegment(int x)
            {
                if (_items.Length == 0 || Width <= 0) return -1;
                int idx = (int)(x / ((float)Width / _items.Length));
                return idx < 0 ? 0 : (idx >= _items.Length ? _items.Length - 1 : idx);
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(HostBackColor);
                Rectangle outer = new Rectangle(0, 0, Width - 1, Height - 1);
                int rOuter = Math.Min(Height / 2, (int)Math.Round(15 * _scale));
                using (GraphicsPath tp = RoundRect(outer, rOuter))
                using (SolidBrush tb = new SolidBrush(TrackColor)) g.FillPath(tb, tp);
                if (_items.Length == 0) return;

                int pad = Math.Max(2, (int)Math.Round(3 * _scale));
                float segW = (Width - pad * 2f) / _items.Length;
                Rectangle selRect = new Rectangle((int)Math.Round(pad + _selectedIndex * segW), pad, (int)Math.Round(segW), Height - pad * 2 - 1);
                using (GraphicsPath sp = RoundRect(selRect, Math.Max(4, rOuter - pad)))
                {
                    using (SolidBrush sb = new SolidBrush(Color.White)) g.FillPath(sb, sp);
                    using (Pen bp = new Pen(Color.FromArgb(45, 160, 142, 126), 1.0f)) g.DrawPath(bp, sp);
                }

                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    for (int i = 0; i < _items.Length; i++)
                    {
                        Color fg = !_itemEnabled[i]
                            ? Color.FromArgb(188, 177, 166)
                            : ((i == _selectedIndex || i == _hoverIndex) ? ColText : ColSubText);
                        using (SolidBrush fb = new SolidBrush(fg))
                            g.DrawString(_items[i], Font, fb, new RectangleF(pad + i * segW, 0.5f, segW, Height), sf);
                    }
                }
            }
        }

        private sealed class ToggleSwitch : Control
        {
            private readonly float _scale;
            private bool _checked;
            private bool _hover;
            public Color HostBackColor = ColCard;

            public bool Checked
            {
                get { return _checked; }
                set
                {
                    if (_checked == value) return;
                    _checked = value;
                    Invalidate();
                    EventHandler h = CheckedChanged;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }

            public event EventHandler CheckedChanged;

            public ToggleSwitch(float scale)
            {
                _scale = scale;
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
                Cursor = Cursors.Hand;
            }

            protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
            protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }
            protected override void OnMouseDown(MouseEventArgs e)
            {
                if (e.Button == MouseButtons.Left && Enabled) Checked = !_checked;
                base.OnMouseDown(e);
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(HostBackColor);
                Rectangle track = new Rectangle(0, 0, Width - 1, Height - 1);
                Color trackCol = _checked
                    ? (_hover ? ColAccentDark : ColAccent)
                    : (_hover ? Color.FromArgb(210, 200, 189) : Color.FromArgb(222, 213, 202));
                using (GraphicsPath tp = RoundRect(track, (Height - 1) / 2))
                using (SolidBrush tb = new SolidBrush(trackCol)) g.FillPath(tb, tp);

                int pad = Math.Max(2, (int)Math.Round(3 * _scale));
                int d = Height - pad * 2 - 1;
                int tx = _checked ? (Width - pad - d - 1) : pad;
                using (SolidBrush sh = new SolidBrush(Color.FromArgb(35, 80, 68, 58))) g.FillEllipse(sh, tx, pad + 1, d, d);
                using (SolidBrush kb = new SolidBrush(Color.White)) g.FillEllipse(kb, tx, pad, d, d);
            }
        }

        private sealed class RoundButton : Control
        {
            private readonly float _scale;
            private bool _hover;
            public bool IsActive;
            public int CornerRadius;
            public Color ActiveBg = ColAccent;
            public Color ActiveHoverBg = ColAccentDark;
            public Color ActiveFg = Color.White;
            public Color InactiveBg = Color.White;
            public Color InactiveFg = ColText;
            public Color BorderColor = Color.Transparent;

            public RoundButton(string text, bool active, float scale)
            {
                Text = text;
                IsActive = active;
                _scale = scale;
                CornerRadius = (int)Math.Round(10 * scale);
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.SupportsTransparentBackColor, true);
                BackColor = Color.Transparent;
                Cursor = Cursors.Hand;
            }

            protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
            protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }

            protected override void OnEnabledChanged(EventArgs e)
            {
                base.OnEnabledChanged(e);
                Cursor = Enabled ? Cursors.Hand : Cursors.Default;
                Invalidate();
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
                Color bg, fg;
                if (!Enabled)
                {
                    bg = Color.FromArgb(245, 241, 236);
                    fg = Color.FromArgb(196, 185, 174);
                }
                else if (IsActive)
                {
                    bg = _hover ? ActiveHoverBg : ActiveBg;
                    fg = ActiveFg;
                }
                else
                {
                    bg = _hover && InactiveBg != Color.Transparent ? ControlPaint.Dark(InactiveBg, 0.03f) : InactiveBg;
                    fg = InactiveFg;
                }
                using (GraphicsPath p = RoundRect(r, CornerRadius))
                {
                    if (bg != Color.Transparent) using (SolidBrush b = new SolidBrush(bg)) g.FillPath(b, p);
                    if (!IsActive && BorderColor != Color.Transparent)
                    {
                        Color bc = Enabled ? BorderColor : Color.FromArgb(232, 224, 216);
                        using (Pen pen = new Pen(bc, 1.0f)) g.DrawPath(pen, p);
                    }
                }
                using (SolidBrush fb = new SolidBrush(fg))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.DrawString(Text, Font, fb, new RectangleF(0, 0.5f, Width, Height), sf);
                }
            }
        }

        private sealed class ProgressRingControl : Control
        {
            private readonly float _scale;
            public int Cups;
            public int TargetCups = 5;

            public ProgressRingControl(float scale)
            {
                _scale = scale;
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
                BackColor = ColCard;
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

                float pad = 12f * _scale;
                float stroke = 13f * _scale;
                RectangleF rect = new RectangleF(pad, pad, Width - pad * 2f, Height - pad * 2f);

                using (Pen track = new Pen(ColTrack, stroke)) g.DrawArc(track, rect, 0, 360);

                int target = Math.Max(1, TargetCups);
                float ratio = Math.Min(1f, (float)Cups / target);
                if (ratio > 0f)
                {
                    Color arcCol = Cups >= target ? Color.FromArgb(108, 186, 152) : ColAccent;
                    using (Pen prog = new Pen(arcCol, stroke))
                    {
                        prog.StartCap = LineCap.Round;
                        prog.EndCap = LineCap.Round;
                        g.DrawArc(prog, rect, -90f, ratio * 360f);
                    }
                }

                string mainText = string.Format("{0} / {1}", Cups, target);
                using (SolidBrush bMain = new SolidBrush(ColText))
                using (SolidBrush bSub = new SolidBrush(ColSubText))
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    g.DrawString(mainText, FontRingBig, bMain, new RectangleF(0, Height * 0.26f, Width, Height * 0.36f), sf);
                    g.DrawString("今日已喝 (杯)", FontCaption, bSub, new RectangleF(0, Height * 0.58f, Width, Height * 0.18f), sf);
                }
            }
        }

        private sealed class WeeklyChartControl : Control
        {
            private readonly float _scale;
            private readonly int[] _cups = new int[7];
            private readonly string[] _labels = new string[7];
            private int _targetCups = 5;

            public WeeklyChartControl(float scale)
            {
                _scale = scale;
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
                BackColor = ColCard;
            }

            public void UpdateData(WaterLogData log, int targetCups)
            {
                _targetCups = Math.Max(1, targetCups);
                string[] weekNames = new string[] { "周日", "周一", "周二", "周三", "周四", "周五", "周六" };
                DateTime today = DateTime.Today;
                for (int i = 0; i < 7; i++)
                {
                    DateTime d = today.AddDays(-(6 - i));
                    _cups[i] = log.GetCups(d);
                    _labels[i] = i == 6 ? "今天" : weekNames[(int)d.DayOfWeek];
                }
                Invalidate();
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;

                int maxVal = Math.Max(_targetCups, 1);
                for (int i = 0; i < 7; i++) if (_cups[i] > maxVal) maxVal = _cups[i];
                int scaleMax = maxVal + 1;

                float top = 22f * _scale;
                float bottom = Height - 28f * _scale;
                float chartH = Math.Max(20f, bottom - top);
                float slotW = Width / 7f;
                float barW = Math.Min(34f * _scale, slotW * 0.54f);

                float goalY = bottom - ((float)_targetCups / scaleMax) * chartH;
                using (Pen dashed = new Pen(Color.FromArgb(150, 178, 162, 146), 1.0f))
                {
                    dashed.DashStyle = DashStyle.Dash;
                    g.DrawLine(dashed, 6f * _scale, goalY, Width - 6f * _scale, goalY);
                }
                using (Pen baseLine = new Pen(ColCardBorder, 1.0f)) g.DrawLine(baseLine, 6f * _scale, bottom, Width - 6f * _scale, bottom);

                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Center;
                    for (int i = 0; i < 7; i++)
                    {
                        float cx = slotW * i + slotW * 0.5f;
                        float bx = cx - barW * 0.5f;
                        int val = _cups[i];
                        float h = val <= 0 ? 0f : Math.Max(8f * _scale, ((float)val / scaleMax) * chartH);
                        float by = bottom - h;

                        using (GraphicsPath slotP = RoundRect(new Rectangle((int)bx, (int)top, (int)barW, (int)chartH), (int)(6 * _scale)))
                        using (SolidBrush sb = new SolidBrush(Color.FromArgb(248, 245, 240))) g.FillPath(sb, slotP);

                        if (val > 0)
                        {
                            Color barCol = val >= _targetCups
                                ? (i == 6 ? Color.FromArgb(108, 186, 152) : Color.FromArgb(136, 200, 172))
                                : (i == 6 ? ColAccent : Color.FromArgb(174, 212, 232));
                            using (GraphicsPath barP = RoundRect(new Rectangle((int)bx, (int)by, (int)barW, (int)Math.Ceiling(h)), (int)(6 * _scale)))
                            using (SolidBrush bb = new SolidBrush(barCol)) g.FillPath(bb, barP);
                        }

                        string labelVal = string.Format("{0}杯", val);
                        float ly = val > 0 ? Math.Max(0f, by - 18f * _scale) : (bottom - 18f * _scale);
                        using (SolidBrush cb = new SolidBrush(val > 0 ? ColText : ColMuted))
                            g.DrawString(labelVal, FontCaption, cb, new RectangleF(cx - slotW * 0.5f, ly, slotW, 18f * _scale), sf);

                        using (SolidBrush db = new SolidBrush(i == 6 ? ColText : ColSubText))
                            g.DrawString(_labels[i], i == 6 ? FontStdBold : FontCaption, db, new RectangleF(cx - slotW * 0.5f, bottom + 5f * _scale, slotW, 20f * _scale), sf);
                    }
                }
            }
        }
    }
}
