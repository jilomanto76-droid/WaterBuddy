using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Windows.Forms;

namespace WaterBuddy
{
    internal sealed class PetForm : Form
    {
        private enum ParticleKind
        {
            Heart = 0,
            Zzz = 1,
            Sparkle = 2,
            WaterDrop = 3,
            Sweat = 4,
            Note = 5,
            Swirl = 6,
            Dust = 7
        }

        private struct Particle
        {
            public bool Active;
            public ParticleKind Kind;
            public float X;
            public float Y;
            public float Vx;
            public float Vy;
            public float Age;
            public float Life;
            public float Size;
            public float SwayPhase;
        }

        private readonly Assets _assets;
        private readonly AppSettings _settings;
        private readonly Random _rng;
        private readonly Timer _animTimer;
        private readonly Timer _singleClickTimer;
        private readonly Particle[] _particles;

        private Bitmap _surface;
        private float _dpiScale = 1.0f;
        private int _catDrawSize;
        private int _padLeft;
        private int _padRight;
        private int _padTop;
        private int _padBottom;
        private Rectangle _catRect;

        private PetState _state = PetState.Idle;
        private PetState _prePetState = PetState.Idle;
        private PoseId _pourBasePose = PoseId.Thirsty;
        private double _stateElapsedSec;
        private double _stateDurationSec;
        private double _globalTimeSec;
        private double _typingToggleAccum;
        private bool _typingFrameB;
        private bool _pullLandDustSpawned;
        private double _sleepTargetBodySec = 24.5;
        private bool _sleepIsAutoIdle;
        private long _lastTickMs;
        private int _lastRenderKey = -1;
        private bool _dirty = true;
        private bool _reminderAutoHideEnabled;
        private double _reminderTimeoutSec;
        private bool _hiddenByFullscreen;
        private bool _hiddenBySnooze;

        // Frozen screenshot frame helper (used only by CLI --preview=pull_* to hold exact phase)
        private bool _freezeAnim;

        // Soft speech bubble
        private string _bubbleText = "";
        private float _bubbleAlpha;
        private float _bubbleTargetAlpha;

        // Particle spawn timers
        private double _particleAccum;
        private double _splashAccum;

        // Dangling pendulum physics (Style A drag)
        private float _danglingAngle;
        private float _danglingAngVel;
        private int _prevDragScreenX;

        // Strict 1s vertical petting tracker
        private bool _hasLastHoverPt;
        private Point _lastHoverPt;
        private bool _petVertTracking;
        private double _petVertStartSec;
        private double _petVertLastMoveSec;
        private float _petVertCumDy;
        private double _lastPetMoveGlobalSec;

        // Mouse click / drag state
        private bool _mouseDown;
        private bool _dragging;
        private Point _mouseDownScreen;
        private Point _dragStartWinPos;
        private Point _pendingClickClientPt;
        private long _lastLeftClickTickMs;

        public event Action OpenDashboardRequested;
        public event Action DrinkCompleted;
        public event Action WaterReminderMissed;
        public event Action SedentaryDismissedOrDone;
        public event Action<int, int> PositionSaved;

        public PetState CurrentState
        {
            get { return _state; }
        }

        public bool IsBusyWithReminderOrAction
        {
            get
            {
                return _state == PetState.Thirsty ||
                       _state == PetState.Dehydrated ||
                       _state == PetState.Pouring ||
                       _state == PetState.Drinking ||
                       _state == PetState.DrinkDone ||
                       _state == PetState.Sedentary ||
                       _state == PetState.Stretching ||
                       _state == PetState.Rolling ||
                       _state == PetState.Dangling ||
                       _state == PetState.PokeBelly ||
                       _state == PetState.SleepYawn ||
                       _state == PetState.SleepWakeStretch ||
                       _state == PetState.TypingReachBehind ||
                       _state == PetState.TypingPullArc ||
                       _state == PetState.TypingPullSettle ||
                       _state == PetState.TypingNormal ||
                       _state == PetState.TypingFrustrated ||
                       _state == PetState.TypingFrantic ||
                       _state == PetState.TypingHeadSlam ||
                       _state == PetState.TypingRecover;
            }
        }

        protected override bool ShowWithoutActivation { get { return true; } }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.Style = NativeMethods.WS_POPUP;
                cp.ExStyle |= NativeMethods.WS_EX_LAYERED |
                              NativeMethods.WS_EX_TOPMOST |
                              NativeMethods.WS_EX_TOOLWINDOW |
                              NativeMethods.WS_EX_NOACTIVATE;
                return cp;
            }
        }

        public PetForm(Assets assets, AppSettings settings, ContextMenuStrip contextMenu)
        {
            _assets = assets;
            _settings = settings;
            _rng = new Random();
            _particles = new Particle[36];

            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            TopMost = true;
            StartPosition = FormStartPosition.Manual;
            DoubleBuffered = false;
            BackColor = Color.Black;
            Text = "WaterBuddy";
            ContextMenuStrip = contextMenu;
            if (_assets.PetHandCursor != null) Cursor = _assets.PetHandCursor;

            _dpiScale = NativeMethods.GetWindowScale(IntPtr.Zero);
            RebuildLayoutAndSurface();
            ApplyInitialPosition();

            _lastTickMs = Environment.TickCount;

            _animTimer = new Timer();
            _animTimer.Interval = 160;
            _animTimer.Tick += OnAnimTick;

            _singleClickTimer = new Timer();
            _singleClickTimer.Interval = 230;
            _singleClickTimer.Tick += OnSingleClickTimerTick;

            UpdateTimerIntervalForState();
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            float newScale = NativeMethods.GetWindowScale(Handle);
            if (Math.Abs(newScale - _dpiScale) > 0.05f)
            {
                _dpiScale = newScale;
                RebuildLayoutAndSurface();
                ApplyInitialPosition();
            }
            _dirty = true;
            RenderLayered();
            _animTimer.Start();
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == NativeMethods.WM_MOUSEACTIVATE)
            {
                m.Result = new IntPtr(NativeMethods.MA_NOACTIVATE);
                return;
            }
            if (m.Msg == Program.WM_SHOW_EXISTING)
            {
                Action h = OpenDashboardRequested;
                if (h != null) h();
                return;
            }
            if (m.Msg == NativeMethods.WM_DPICHANGED)
            {
                int dpi = m.WParam.ToInt32() & 0xFFFF;
                if (dpi >= 96)
                {
                    float nextScale = dpi / 96.0f;
                    if (Math.Abs(nextScale - _dpiScale) > 0.02f)
                    {
                        _dpiScale = nextScale;
                        RebuildLayoutAndSurface();
                        ClampWindowToWorkingArea();
                        _dirty = true;
                        RenderLayered();
                    }
                }
            }
            base.WndProc(ref m);
        }

        public void ShowNoActivate()
        {
            if (!IsHandleCreated) CreateHandle();
            if (_hiddenByFullscreen || _hiddenBySnooze) return;
            NativeMethods.ShowWindow(Handle, NativeMethods.SW_SHOWNOACTIVATE);
            NativeMethods.SetWindowPos(
                Handle,
                NativeMethods.HWND_TOPMOST,
                0, 0, 0, 0,
                NativeMethods.SWP_NOMOVE | NativeMethods.SWP_NOSIZE | NativeMethods.SWP_NOACTIVATE | NativeMethods.SWP_SHOWWINDOW);
            _dirty = true;
            RenderLayered();
        }

        public void SetFullscreenHidden(bool hidden)
        {
            if (_hiddenByFullscreen == hidden) return;
            _hiddenByFullscreen = hidden;
            SyncVisibility();
        }

        public void SetSnoozeHidden(bool hidden)
        {
            if (_hiddenBySnooze == hidden) return;
            _hiddenBySnooze = hidden;
            SyncVisibility();
        }

        private void SyncVisibility()
        {
            if (!IsHandleCreated) return;
            if (_hiddenByFullscreen || _hiddenBySnooze) NativeMethods.ShowWindow(Handle, NativeMethods.SW_HIDE);
            else ShowNoActivate();
        }

        public void RefreshAppearanceSettings()
        {
            int targetDraw = Math.Max(96, (int)Math.Round(_settings.PetSizePx * _dpiScale));
            if (targetDraw != _catDrawSize)
            {
                int oldCatCenterX = Left + _padLeft + _catDrawSize / 2;
                int oldCatBottomY = Top + _padTop + _catDrawSize;
                RebuildLayoutAndSurface();
                Location = new Point(oldCatCenterX - _padLeft - _catDrawSize / 2, oldCatBottomY - _padTop - _catDrawSize);
                ClampWindowToWorkingArea();
            }
            if (!_settings.ShowBubbles) _bubbleTargetAlpha = 0f;
            else if (_state == PetState.Thirsty || _state == PetState.Dehydrated || _state == PetState.Sedentary) _bubbleTargetAlpha = 1f;
            _dirty = true;
            RenderLayered();
        }

        public void ResetToDefaultCorner()
        {
            _settings.HasSavedPosition = false;
            ApplyInitialPosition();
            _dirty = true;
            RenderLayered();
        }

        public void ForceRepaintStyleSwitch()
        {
            if (_settings.Style == PetStyle.StyleB && (_state == PetState.Dangling || _state == PetState.PokeBelly))
                TriggerIdleReset();
            _lastRenderKey = -1;
            _dirty = true;
            RenderLayered();
        }

        public void TriggerThirstyReminder(bool autoHide, double timeoutSec)
        {
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = autoHide;
            _reminderTimeoutSec = timeoutSec;
            _pourBasePose = PoseId.Thirsty;
            EnterState(PetState.Thirsty, timeoutSec, _rng.Next(2) == 0 ? "有点渴了喵…" : "水盆空啦，点我倒水~");
        }

        public void TriggerDehydratedReminder(bool autoHide, double timeoutSec)
        {
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = autoHide;
            _reminderTimeoutSec = timeoutSec;
            _pourBasePose = PoseId.Dehydrated;
            EnterState(PetState.Dehydrated, timeoutSec, "要晒成猫干啦…");
            SpawnParticle(ParticleKind.Sweat, _catRect.Left + _catRect.Width * 0.62f, _catRect.Top + _catRect.Height * 0.44f, 0f, 18f * _dpiScale, 1.1f, 7.5f * _dpiScale);
        }

        public void TriggerSedentaryReminder(bool autoHide, double timeoutSec)
        {
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = autoHide;
            _reminderTimeoutSec = timeoutSec;
            EnterState(PetState.Sedentary, timeoutSec, _rng.Next(2) == 0 ? "坐麻了喵…起来动动？" : "腰酸背痛喵，伸个懒腰！");
            SpawnParticle(ParticleKind.Sweat, _catRect.Left + _catRect.Width * 0.72f, _catRect.Top + _catRect.Height * 0.25f, 4f * _dpiScale, 14f * _dpiScale, 1.0f, 8.0f * _dpiScale);
        }

        public void TriggerIdleReset()
        {
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = false;
            _sleepIsAutoIdle = false;
            _bubbleTargetAlpha = 0f;
            EnterState(PetState.Idle, 0, "");
        }

        public void TriggerSleepTheater(bool autoIdle, bool forceOverride)
        {
            if (!forceOverride && IsBusyWithReminderOrAction) return;
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = false;
            _sleepIsAutoIdle = autoIdle;
            _sleepTargetBodySec = autoIdle ? 3600.0 : 24.5;
            EnterState(PetState.SleepYawn, 2.4, "哈啊～有点困喵…");
        }

        /// <summary>
        /// TRUE multi-beat pull-keyboard-from-behind theater (~29s):
        /// ReachBehind (0.55s) -> PullArc (0.95s, behind->front Bézier) -> PullSettle (0.85s)
        /// -> Normal (6.0s) -> Frustrated (6.5s) -> Frantic (6.0s) -> HeadSlam (5.5s) -> Recover w/ reverse tuck arc (2.4s).
        /// </summary>
        public void TriggerTypingTheater(bool forceOverride)
        {
            if (!forceOverride && IsBusyWithReminderOrAction) return;
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = false;
            _typingToggleAccum = 0;
            _typingFrameB = false;
            _pullLandDustSpawned = false;
            EnterState(PetState.TypingReachBehind, 0.55, "等等，掏个家伙…");
        }

        public void TriggerPetPreview(double durationSec)
        {
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = false;
            _prePetState = PetState.Idle;
            _lastPetMoveGlobalSec = _globalTimeSec;
            EnterState(PetState.Petting, durationSec, "呼噜呼噜～");
            SpawnPetBurst();
        }

        public void TriggerDanglingPreview(double durationSec)
        {
            if (_settings.Style != PetStyle.StyleA) { TriggerIdleBounce(); return; }
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = false;
            _danglingAngle = 10f;
            _danglingAngVel = -14f;
            EnterState(PetState.Dangling, durationSec, "被拎起来啦喵！");
        }

        public void TriggerPokeBelly()
        {
            if (_settings.Style != PetStyle.StyleA) { TriggerIdleBounce(); return; }
            _freezeAnim = false;
            ClearParticles();
            _reminderAutoHideEnabled = false;
            EnterState(PetState.PokeBelly, 2.0, "痒痒的喵～");
            SpawnSparkleBurst(_catRect.Left + _catRect.Width * 0.50f, _catRect.Top + _catRect.Height * 0.56f, 4);
        }

        public void StartPourAndDrink()
        {
            _freezeAnim = false;
            _pourBasePose = (_state == PetState.Dehydrated) ? PoseId.Dehydrated : PoseId.Thirsty;
            _reminderAutoHideEnabled = false;
            _splashAccum = 0;
            ClearParticles();
            EnterState(PetState.Pouring, 1.35, "倒水中…咕嘟咕嘟");
        }

        public void StartStretchAndRoll()
        {
            _freezeAnim = false;
            _reminderAutoHideEnabled = false;
            ClearParticles();
            EnterState(PetState.Stretching, 1.80, "呼～大伸懒腰！");
        }

        public void TriggerIdleBounce()
        {
            if (_state == PetState.Sleep)
            {
                _sleepIsAutoIdle = false;
                EnterState(PetState.SleepWakeStretch, 2.2, "伸个懒腰醒啦～");
                return;
            }
            EnterState(PetState.Bounce, 0.58, "");
            SpawnSparkleBurst(_catRect.Left + _catRect.Width * 0.50f, _catRect.Top + _catRect.Height * 0.25f, 2);
        }

        public void WakeFromAutoSleepIfIdle()
        {
            if (_sleepIsAutoIdle && (_state == PetState.Sleep || _state == PetState.SleepYawn))
            {
                _sleepIsAutoIdle = false;
                ClearParticles();
                EnterState(PetState.SleepWakeStretch, 2.2, "伸个懒腰醒啦～");
            }
        }

        public void SetForcedPoseForScreenshot(string name)
        {
            if (string.IsNullOrEmpty(name)) return;
            string k = name.Trim().ToLowerInvariant();
            ClearParticles();
            _reminderAutoHideEnabled = false;
            _sleepIsAutoIdle = false;
            _freezeAnim = false;

            switch (k)
            {
                case "idle": TriggerIdleReset(); break;
                case "thirsty": TriggerThirstyReminder(false, 999); break;
                case "dehydrated": TriggerDehydratedReminder(false, 999); break;
                case "sedentary": TriggerSedentaryReminder(false, 999); break;
                case "yawn": EnterState(PetState.SleepYawn, 999, "哈啊～有点困喵…"); break;
                case "sleep": EnterState(PetState.Sleep, 999, ""); SpawnInitialZzz(); break;
                case "typing":
                case "typing_normal": EnterState(PetState.TypingNormal, 999, ""); break;
                case "pull_reach":
                    EnterState(PetState.TypingReachBehind, 0.55, "等等，掏个家伙…");
                    _stateElapsedSec = 0.30;
                    _freezeAnim = true;
                    break;
                case "pull_behind":
                    EnterState(PetState.TypingPullArc, 0.95, "等等，掏个家伙…");
                    _stateElapsedSec = 0.26;
                    _freezeAnim = true;
                    break;
                case "pull_front":
                    EnterState(PetState.TypingPullArc, 0.95, "开始搬砖喵～");
                    _stateElapsedSec = 0.66;
                    _freezeAnim = true;
                    break;
                case "pull_arc":
                    TriggerTypingTheater(true);
                    break;
                case "pull_keyboard":
                    EnterState(PetState.TypingPullSettle, 999, "开始搬砖喵～");
                    break;
                case "typing_tuck_front":
                    EnterState(PetState.TypingRecover, 2.4, "收工收工喵～");
                    _stateElapsedSec = 0.25;
                    _freezeAnim = true;
                    break;
                case "typing_tuck_behind":
                    EnterState(PetState.TypingRecover, 2.4, "收工收工喵～");
                    _stateElapsedSec = 0.72;
                    _freezeAnim = true;
                    break;
                case "typing_frustrated":
                    EnterState(PetState.TypingFrustrated, 999, "怎么写不对喵…");
                    SpawnParticle(ParticleKind.Sweat, _catRect.Left + _catRect.Width * 0.72f, _catRect.Top + _catRect.Height * 0.24f, 3f * _dpiScale, 14f * _dpiScale, 2.0f, 7.8f * _dpiScale);
                    break;
                case "typing_frantic":
                    EnterState(PetState.TypingFrantic, 999, "敲敲敲！！");
                    SpawnSparkleBurst(_catRect.Left + _catRect.Width * 0.56f, _catRect.Top + _catRect.Height * 0.30f, 4);
                    break;
                case "head_slam":
                    EnterState(PetState.TypingHeadSlam, 999, "摆烂了喵…");
                    _stateElapsedSec = 0.65;
                    SpawnParticle(ParticleKind.Swirl, _catRect.Left + _catRect.Width * 0.44f, _catRect.Top + _catRect.Height * 0.36f, 0f, -6f * _dpiScale, 3.0f, 10f * _dpiScale);
                    break;
                case "pet":
                case "pet_happy": TriggerPetPreview(999); break;
                case "dangling":
                    TriggerDanglingPreview(999);
                    _danglingAngle = 7.5f;
                    _danglingAngVel = 0f;
                    break;
                case "poke_belly":
                    if (_settings.Style == PetStyle.StyleA)
                    {
                        EnterState(PetState.PokeBelly, 999, "痒痒的喵～");
                        SpawnSparkleBurst(_catRect.Left + _catRect.Width * 0.50f, _catRect.Top + _catRect.Height * 0.52f, 4);
                    }
                    else EnterState(PetState.Idle, 0, "");
                    break;
            }
            if (_bubbleTargetAlpha > 0f && _settings.ShowBubbles) _bubbleAlpha = 1f;
            _dirty = true;
            RenderLayered();
        }

        private void SpawnInitialZzz()
        {
            SpawnParticle(ParticleKind.Zzz, _catRect.Left + _catRect.Width * 0.60f, _catRect.Top + _catRect.Height * 0.42f, 6f * _dpiScale, -16f * _dpiScale, 2.3f, 11.5f * _dpiScale);
            SpawnParticle(ParticleKind.Zzz, _catRect.Left + _catRect.Width * 0.66f, _catRect.Top + _catRect.Height * 0.28f, 5f * _dpiScale, -14f * _dpiScale, 2.4f, 13.5f * _dpiScale);
        }

        private void EnterState(PetState newState, double durationSec, string bubbleText)
        {
            _state = newState;
            _stateElapsedSec = 0;
            _stateDurationSec = durationSec;
            _particleAccum = 0;

            if (!string.IsNullOrEmpty(bubbleText) && _settings.ShowBubbles)
            {
                _bubbleText = bubbleText;
                _bubbleTargetAlpha = 1f;
            }
            else _bubbleTargetAlpha = 0f;

            UpdateTimerIntervalForState();
            _dirty = true;
        }

        private void UpdateTimerIntervalForState()
        {
            int interval;
            switch (_state)
            {
                case PetState.Idle:
                case PetState.Sleep:
                    interval = 160;
                    break;
                case PetState.TypingNormal:
                    interval = 110;
                    break;
                case PetState.Thirsty:
                case PetState.Dehydrated:
                case PetState.Sedentary:
                    interval = 40;
                    break;
                default:
                    interval = 25; // ~40 fps silky smooth keyboard pull arc & slams!
                    break;
            }
            if (_animTimer.Interval != interval) _animTimer.Interval = interval;
        }

        private void RebuildLayoutAndSurface()
        {
            _catDrawSize = Math.Max(96, (int)Math.Round(_settings.PetSizePx * _dpiScale));
            _padLeft = (int)Math.Round(_catDrawSize * 0.28f);
            _padRight = (int)Math.Round(_catDrawSize * 0.28f);
            _padTop = (int)Math.Round(_catDrawSize * 0.44f);
            _padBottom = (int)Math.Round(_catDrawSize * 0.08f);

            int winW = _catDrawSize + _padLeft + _padRight;
            int winH = _catDrawSize + _padTop + _padBottom;
            _catRect = new Rectangle(_padLeft, _padTop, _catDrawSize, _catDrawSize);

            Size = new Size(winW, winH);
            if (_surface != null) { _surface.Dispose(); _surface = null; }
            _surface = new Bitmap(winW, winH, PixelFormat.Format32bppPArgb);
            _lastRenderKey = -1;
            _dirty = true;
        }

        private void ApplyInitialPosition()
        {
            if (_settings.HasSavedPosition)
            {
                Location = new Point(_settings.PetX, _settings.PetY);
                ClampWindowToWorkingArea();
            }
            else
            {
                Rectangle wa = Screen.PrimaryScreen.WorkingArea;
                int x = wa.Right - Width + _padRight - (int)Math.Round(18 * _dpiScale);
                int y = wa.Bottom - Height + _padBottom - (int)Math.Round(2 * _dpiScale);
                Location = new Point(x, y);
            }
        }

        private void ClampWindowToWorkingArea()
        {
            Point catCenter = new Point(Left + _padLeft + _catDrawSize / 2, Top + _padTop + _catDrawSize / 2);
            Rectangle wa = Screen.FromPoint(catCenter).WorkingArea;

            int minX = wa.Left - _padLeft;
            int maxX = wa.Right - Width + _padRight;
            int minY = wa.Top - _padTop;
            int maxY = wa.Bottom - Height + _padBottom;

            int nx = Left < minX ? minX : (Left > maxX ? maxX : Left);
            int ny = Top < minY ? minY : (Top > maxY ? maxY : Top);
            if (nx != Left || ny != Top) Location = new Point(nx, ny);
        }

        private void OnAnimTick(object sender, EventArgs e)
        {
            if (_freezeAnim || _hiddenByFullscreen || _hiddenBySnooze || !IsHandleCreated) return;

            long nowMs = Environment.TickCount;
            double dt = unchecked(nowMs - _lastTickMs) / 1000.0;
            _lastTickMs = nowMs;
            if (dt < 0.001) dt = 0.001;
            if (dt > 0.25) dt = 0.25;

            _globalTimeSec += dt;
            _stateElapsedSec += dt;

            bool bubbleAnimating = false;
            if (Math.Abs(_bubbleAlpha - _bubbleTargetAlpha) > 0.005f)
            {
                float speed = _bubbleTargetAlpha > _bubbleAlpha ? 4.4f : 3.0f;
                if (_bubbleAlpha < _bubbleTargetAlpha) _bubbleAlpha = Math.Min(_bubbleTargetAlpha, _bubbleAlpha + (float)dt * speed);
                else _bubbleAlpha = Math.Max(_bubbleTargetAlpha, _bubbleAlpha - (float)dt * speed);
                bubbleAnimating = true;
            }

            bool hasParticles = UpdateParticles(dt);

            switch (_state)
            {
                // === Sleep Theater (~30s) ===
                case PetState.SleepYawn:
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        EnterState(PetState.Sleep, _sleepTargetBodySec, "");
                        SpawnInitialZzz();
                    }
                    _dirty = true;
                    break;

                case PetState.Sleep:
                    _particleAccum += dt;
                    if (_particleAccum >= 1.35)
                    {
                        _particleAccum = 0;
                        float zx = _catRect.Left + _catRect.Width * (0.58f + (float)_rng.NextDouble() * 0.14f);
                        float zy = _catRect.Top + _catRect.Height * 0.42f;
                        SpawnParticle(ParticleKind.Zzz, zx, zy, 7f * _dpiScale, -16f * _dpiScale, 2.3f, (9.5f + (float)_rng.NextDouble() * 4f) * _dpiScale);
                    }
                    if (_stateDurationSec > 0 && _stateElapsedSec >= _stateDurationSec)
                    {
                        _sleepIsAutoIdle = false;
                        ClearParticles();
                        EnterState(PetState.SleepWakeStretch, 2.8, "伸个懒腰醒啦～");
                    }
                    break;

                case PetState.SleepWakeStretch:
                    if (_stateElapsedSec >= _stateDurationSec) EnterState(PetState.Idle, 0, "");
                    _dirty = true;
                    break;

                // === TRUE Multi-Beat Typing Pull-From-Behind & Meltdown Theater ===
                case PetState.TypingReachBehind:
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        _pullLandDustSpawned = false;
                        EnterState(PetState.TypingPullArc, 0.95, "等等，掏个家伙…");
                    }
                    _dirty = true;
                    break;

                case PetState.TypingPullArc:
                    if (!_pullLandDustSpawned && _stateElapsedSec >= 0.80)
                    {
                        _pullLandDustSpawned = true;
                        float dir = _assets.GetKeyboardSide();
                        float lx = _catRect.Left + _catRect.Width * (dir > 0 ? 0.66f : 0.34f);
                        float ly = _catRect.Top + _catRect.Height * 0.84f;
                        SpawnSparkleBurst(lx, ly - 8f * _dpiScale, 3);
                        SpawnDustPuff(lx, ly, dir);
                    }
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        EnterState(PetState.TypingPullSettle, 0.85, "开始搬砖喵～");
                    }
                    _dirty = true;
                    break;

                case PetState.TypingPullSettle:
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        _typingToggleAccum = 0;
                        _typingFrameB = false;
                        EnterState(PetState.TypingNormal, 6.0, "");
                    }
                    _dirty = true;
                    break;

                case PetState.TypingNormal:
                    _typingToggleAccum += dt;
                    if (_typingToggleAccum >= 0.23) { _typingToggleAccum -= 0.23; _typingFrameB = !_typingFrameB; _dirty = true; }
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        EnterState(PetState.TypingFrustrated, 6.5, "怎么写不对喵…");
                        SpawnParticle(ParticleKind.Sweat, _catRect.Left + _catRect.Width * 0.72f, _catRect.Top + _catRect.Height * 0.24f, 3f * _dpiScale, 14f * _dpiScale, 1.15f, 7.8f * _dpiScale);
                    }
                    break;

                case PetState.TypingFrustrated:
                    _particleAccum += dt;
                    if (_particleAccum >= 2.0)
                    {
                        _particleAccum = 0;
                        SpawnParticle(ParticleKind.Sweat, _catRect.Left + _catRect.Width * 0.72f, _catRect.Top + _catRect.Height * 0.24f, 3f * _dpiScale, 14f * _dpiScale, 1.1f, 7.6f * _dpiScale);
                    }
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        _typingToggleAccum = 0;
                        _typingFrameB = false;
                        EnterState(PetState.TypingFrantic, 6.0, "敲敲敲！！");
                    }
                    _dirty = true;
                    break;

                case PetState.TypingFrantic:
                    double fp = Math.Min(1.0, _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                    double interval = 0.150 - 0.065 * fp;
                    _typingToggleAccum += dt;
                    if (_typingToggleAccum >= interval) { _typingToggleAccum -= interval; _typingFrameB = !_typingFrameB; }
                    _particleAccum += dt;
                    if (_particleAccum >= 0.28)
                    {
                        _particleAccum = 0;
                        SpawnSparkleBurst(_catRect.Left + _catRect.Width * (0.40f + (float)_rng.NextDouble() * 0.30f), _catRect.Top + _catRect.Height * 0.62f, 1);
                    }
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        ClearParticles();
                        EnterState(PetState.TypingHeadSlam, 5.5, "摆烂了喵…");
                        SpawnParticle(ParticleKind.Swirl, _catRect.Left + _catRect.Width * 0.44f, _catRect.Top + _catRect.Height * 0.36f, 0f, -8f * _dpiScale, 1.9f, 9.5f * _dpiScale);
                    }
                    _dirty = true;
                    break;

                case PetState.TypingHeadSlam:
                    _particleAccum += dt;
                    if (_particleAccum >= 2.1)
                    {
                        _particleAccum = 0;
                        SpawnParticle(ParticleKind.Swirl, _catRect.Left + _catRect.Width * 0.44f, _catRect.Top + _catRect.Height * 0.36f, 0f, -7f * _dpiScale, 1.8f, 9.0f * _dpiScale);
                    }
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        EnterState(PetState.TypingRecover, 2.4, "收工收工喵～");
                    }
                    _dirty = true;
                    break;

                case PetState.TypingRecover:
                    if (_stateElapsedSec >= _stateDurationSec) EnterState(PetState.Idle, 0, "");
                    _dirty = true;
                    break;

                // === Style-A exclusives ===
                case PetState.Dangling:
                    float fdt = (float)dt;
                    float accel = -38f * _danglingAngle - 6.2f * _danglingAngVel;
                    _danglingAngVel += accel * fdt;
                    _danglingAngle += _danglingAngVel * fdt;
                    if (_danglingAngle > 18f) { _danglingAngle = 18f; _danglingAngVel *= -0.3f; }
                    if (_danglingAngle < -18f) { _danglingAngle = -18f; _danglingAngVel *= -0.3f; }
                    if (!_dragging && _stateDurationSec > 0 && _stateElapsedSec >= _stateDurationSec) EnterState(PetState.Bounce, 0.50, "");
                    _dirty = true;
                    break;

                case PetState.PokeBelly:
                    _particleAccum += dt;
                    if (_particleAccum >= 0.48)
                    {
                        _particleAccum = 0;
                        SpawnSparkleBurst(_catRect.Left + _catRect.Width * 0.50f, _catRect.Top + _catRect.Height * 0.54f, 1);
                    }
                    if (_stateElapsedSec >= _stateDurationSec) EnterState(PetState.Idle, 0, "");
                    _dirty = true;
                    break;

                // === Petting & Bounce ===
                case PetState.Petting:
                    _particleAccum += dt;
                    if (_particleAccum >= 0.42)
                    {
                        _particleAccum = 0;
                        float hx = _catRect.Left + _catRect.Width * (0.28f + (float)_rng.NextDouble() * 0.44f);
                        float hy = _catRect.Top + _catRect.Height * 0.20f;
                        SpawnParticle(_rng.Next(4) == 0 ? ParticleKind.Note : ParticleKind.Heart, hx, hy, ((float)_rng.NextDouble() - 0.5f) * 14f * _dpiScale, -24f * _dpiScale, 1.4f, (8.5f + (float)_rng.NextDouble() * 3.5f) * _dpiScale);
                    }
                    if (_stateDurationSec > 0 && _stateElapsedSec >= _stateDurationSec) EnterState(PetState.Idle, 0, "");
                    else if (_stateDurationSec <= 0 && (_globalTimeSec - _lastPetMoveGlobalSec) >= 1.0)
                        EnterState(_prePetState == PetState.TypingNormal ? PetState.Idle : _prePetState, 0, "");
                    _dirty = true;
                    break;

                case PetState.Bounce:
                    if (_stateElapsedSec >= _stateDurationSec) EnterState(PetState.Idle, 0, "");
                    _dirty = true;
                    break;

                // === Water & Dehydrated ===
                case PetState.Thirsty:
                    if (_reminderAutoHideEnabled && _stateElapsedSec >= _reminderTimeoutSec)
                    {
                        _reminderAutoHideEnabled = false;
                        EnterState(PetState.Idle, 0, "");
                        Action h = WaterReminderMissed;
                        if (h != null) h();
                    }
                    break;

                case PetState.Dehydrated:
                    _particleAccum += dt;
                    if (_particleAccum >= 2.2)
                    {
                        _particleAccum = 0;
                        SpawnParticle(ParticleKind.Sweat, _catRect.Left + _catRect.Width * 0.60f, _catRect.Top + _catRect.Height * 0.46f, 0f, 16f * _dpiScale, 1.15f, 7.5f * _dpiScale);
                    }
                    if (_reminderAutoHideEnabled && _stateElapsedSec >= _reminderTimeoutSec)
                    {
                        _reminderAutoHideEnabled = false;
                        EnterState(PetState.Idle, 0, "");
                        Action h = WaterReminderMissed;
                        if (h != null) h();
                    }
                    _dirty = true;
                    break;

                case PetState.Pouring:
                    _splashAccum += dt;
                    if (_stateElapsedSec >= 0.25 && _stateElapsedSec <= 1.10 && _splashAccum >= 0.085)
                    {
                        _splashAccum = 0;
                        PointF bowl = GetBowlScreenInCanvas(_pourBasePose);
                        SpawnParticle(ParticleKind.WaterDrop, bowl.X, bowl.Y - 2f * _dpiScale, ((float)_rng.NextDouble() - 0.5f) * 34f * _dpiScale, -(26f + (float)_rng.NextDouble() * 20f) * _dpiScale, 0.55f, 3.6f * _dpiScale);
                    }
                    if (_stateElapsedSec >= _stateDurationSec) EnterState(PetState.Drinking, 2.20, "");
                    _dirty = true;
                    break;

                case PetState.Drinking:
                    _particleAccum += dt;
                    if (_particleAccum >= 0.35)
                    {
                        _particleAccum = 0;
                        PointF bowl = GetBowlScreenInCanvas(PoseId.DrinkLap);
                        SpawnParticle(ParticleKind.WaterDrop, bowl.X + ((float)_rng.NextDouble() - 0.5f) * 18f * _dpiScale, bowl.Y - 4f * _dpiScale, ((float)_rng.NextDouble() - 0.5f) * 16f * _dpiScale, -18f * _dpiScale, 0.45f, 2.8f * _dpiScale);
                    }
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        EnterState(PetState.DrinkDone, 1.35, "吨吨吨，好爽喵～");
                        SpawnSparkleBurst(_catRect.Left + _catRect.Width * 0.52f, _catRect.Top + _catRect.Height * 0.22f, 5);
                        Action h = DrinkCompleted;
                        if (h != null) h();
                    }
                    _dirty = true;
                    break;

                case PetState.DrinkDone:
                    if (_stateElapsedSec >= _stateDurationSec) EnterState(PetState.Idle, 0, "");
                    _dirty = true;
                    break;

                case PetState.Sedentary:
                    _particleAccum += dt;
                    if (_particleAccum >= 1.9)
                    {
                        _particleAccum = 0;
                        SpawnParticle(ParticleKind.Sweat, _catRect.Left + _catRect.Width * 0.72f, _catRect.Top + _catRect.Height * 0.24f, 3f * _dpiScale, 14f * _dpiScale, 1.05f, 7.8f * _dpiScale);
                    }
                    if (_reminderAutoHideEnabled && _stateElapsedSec >= _reminderTimeoutSec)
                    {
                        _reminderAutoHideEnabled = false;
                        EnterState(PetState.Idle, 0, "");
                        Action h = SedentaryDismissedOrDone;
                        if (h != null) h();
                    }
                    _dirty = true;
                    break;

                case PetState.Stretching:
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        EnterState(PetState.Rolling, 2.00, "伸个大懒腰～舒服！");
                        SpawnSparkleBurst(_catRect.Left + _catRect.Width * 0.50f, _catRect.Top + _catRect.Height * 0.30f, 5);
                    }
                    _dirty = true;
                    break;

                case PetState.Rolling:
                    _particleAccum += dt;
                    if (_particleAccum >= 0.55)
                    {
                        _particleAccum = 0;
                        SpawnSparkleBurst(_catRect.Left + _catRect.Width * (0.28f + (float)_rng.NextDouble() * 0.44f), _catRect.Top + _catRect.Height * 0.34f, 1);
                    }
                    if (_stateElapsedSec >= _stateDurationSec)
                    {
                        EnterState(PetState.Idle, 0, "");
                        Action h = SedentaryDismissedOrDone;
                        if (h != null) h();
                    }
                    _dirty = true;
                    break;

                case PetState.Idle:
                    int phaseKey = (int)Math.Floor((Math.Sin(_globalTimeSec * 2.1) + 1.0) * 8.0);
                    if (phaseKey != _lastRenderKey) { _lastRenderKey = phaseKey; _dirty = true; }
                    break;
            }

            if (_dirty || hasParticles || bubbleAnimating)
            {
                RenderLayered();
                _dirty = false;
            }
        }

        private PoseId ResolveCurrentPose()
        {
            switch (_state)
            {
                case PetState.SleepYawn: return PoseId.Yawn;
                case PetState.Sleep: return PoseId.Sleep;
                case PetState.SleepWakeStretch: return PoseId.Stretch;
                case PetState.TypingReachBehind: return PoseId.Idle;
                case PetState.TypingPullArc: return PoseId.Idle;
                case PetState.TypingPullSettle: return PoseId.PullKeyboard;
                case PetState.TypingNormal: return _typingFrameB ? PoseId.TypingB : PoseId.TypingA;
                case PetState.TypingFrustrated: return PoseId.TypingFrustrated;
                case PetState.TypingFrantic: return _typingFrameB ? PoseId.TypingFrantic : PoseId.TypingB;
                case PetState.TypingHeadSlam: return PoseId.HeadSlam;
                case PetState.TypingRecover: return PoseId.Idle;
                case PetState.Dangling: return _settings.Style == PetStyle.StyleA ? PoseId.Dangling : PoseId.Idle;
                case PetState.PokeBelly: return _settings.Style == PetStyle.StyleA ? PoseId.PokeBelly : PoseId.Idle;
                case PetState.Petting: return PoseId.PetHappy;
                case PetState.Bounce: return _stateElapsedSec < 0.40 ? PoseId.PetHappy : PoseId.Idle;
                case PetState.Thirsty: return PoseId.Thirsty;
                case PetState.Dehydrated: return PoseId.Dehydrated;
                case PetState.Pouring: return _pourBasePose;
                case PetState.Drinking: return PoseId.DrinkLap;
                case PetState.DrinkDone: return PoseId.DrinkDone;
                case PetState.Sedentary: return PoseId.SedentaryFidget;
                case PetState.Stretching: return PoseId.Stretch;
                case PetState.Rolling: return PoseId.Roll;
                default: return PoseId.Idle;
            }
        }

        private PointF GetBowlScreenInCanvas(PoseId pose)
        {
            PointF norm = _assets.GetBowlAnchor(pose);
            return new PointF(_catRect.Left + norm.X * _catRect.Width, _catRect.Top + norm.Y * _catRect.Height);
        }

        private void RenderLayered()
        {
            if (_surface == null || !IsHandleCreated) return;

            using (Graphics g = Graphics.FromImage(_surface))
            {
                g.CompositingMode = CompositingMode.SourceOver;
                g.CompositingQuality = CompositingQuality.HighQuality;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;
                g.Clear(Color.Transparent);

                PoseId pose = ResolveCurrentPose();
                Bitmap sprite = _assets.GetPose(pose);

                // Keyboard arc direction matches active (breed, style) artwork!
                float kbDir = _assets.GetKeyboardSide();

                // Check if animated GDI+ mini keyboard should draw BEHIND the cat sprite
                bool drawKbBehind = false;
                bool drawKbFront = false;
                PointF kbPos = PointF.Empty;
                float kbScale = 1f;
                float kbAngle = 0f;
                float kbAlpha = 1f;

                if (_state == PetState.TypingPullArc)
                {
                    float t = Clamp01((float)(_stateElapsedSec / Math.Max(0.1, _stateDurationSec)));
                    ComputePullArcKeyboard(t, kbDir, false, out kbPos, out kbScale, out kbAngle, out kbAlpha, out drawKbBehind);
                    drawKbFront = !drawKbBehind;
                }
                else if (_state == PetState.TypingRecover && _stateElapsedSec <= 1.0)
                {
                    float t = Clamp01((float)(_stateElapsedSec / 1.0));
                    ComputePullArcKeyboard(t, kbDir, true, out kbPos, out kbScale, out kbAngle, out kbAlpha, out drawKbBehind);
                    drawKbFront = !drawKbBehind;
                }

                // LAYER 1: Keyboard behind cat (emerging from behind upper back/shoulder!)
                if (drawKbBehind && kbAlpha > 0.01f)
                {
                    DrawMiniMechKeyboard(g, kbPos.X, kbPos.Y, kbScale, kbAngle, kbAlpha, kbDir);
                }

                // LAYER 2: Kitten sprite
                if (_state == PetState.Dangling && _settings.Style == PetStyle.StyleA && sprite != null)
                {
                    float pivotX = _catRect.Left + _catRect.Width * 0.50f;
                    float pivotY = _catRect.Top + _catRect.Height * 0.14f;
                    GraphicsState ds = g.Save();
                    g.TranslateTransform(pivotX, pivotY);
                    g.RotateTransform(_danglingAngle);
                    g.DrawImage(sprite, new RectangleF(-_catRect.Width * 0.50f, -_catRect.Height * 0.14f, _catRect.Width, _catRect.Height), new RectangleF(0, 0, sprite.Width, sprite.Height), GraphicsUnit.Pixel);
                    g.Restore(ds);
                }
                else
                {
                    float sx = 1.0f, sy = 1.0f, tx = 0f, ty = 0f, rotDeg = 0f;

                    switch (_state)
                    {
                        case PetState.Idle:
                            float br = (float)Math.Sin(_globalTimeSec * 2.1);
                            sy = 1.0f + 0.015f * br;
                            sx = 1.0f - 0.008f * br;
                            break;

                        case PetState.SleepYawn:
                            double yp = Math.Min(1.0, _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                            float inhale = (float)Math.Sin(yp * Math.PI);
                            sy = 1.0f + 0.055f * inhale;
                            sx = 1.0f - 0.025f * inhale;
                            ty = -2.5f * _dpiScale * inhale;
                            break;

                        case PetState.Sleep:
                            float sl = (float)Math.Sin(_globalTimeSec * 1.45);
                            sy = 1.0f + 0.022f * sl;
                            sx = 1.0f - 0.010f * sl;
                            break;

                        case PetState.SleepWakeStretch:
                            double wp = Math.Min(1.0, _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                            float we = (float)Math.Sin(wp * Math.PI);
                            sx = 1.0f + 0.085f * we;
                            sy = 1.0f - 0.04f * we;
                            break;

                        case PetState.TypingReachBehind:
                            // Twist & lean sideways as if reaching behind its back!
                            float rp = Clamp01((float)(_stateElapsedSec / Math.Max(0.1, _stateDurationSec)));
                            float easeR = (float)Math.Sin(rp * Math.PI * 0.65);
                            rotDeg = -8.5f * kbDir * easeR;
                            tx = -4.5f * _dpiScale * kbDir * easeR;
                            sy = 1.0f - 0.035f * easeR;
                            sx = 1.0f + 0.025f * easeR;
                            break;

                        case PetState.TypingPullArc:
                            // Swing smoothly back upright: -8 -> +4 -> 0
                            float ap = Clamp01((float)(_stateElapsedSec / Math.Max(0.1, _stateDurationSec)));
                            if (ap < 0.55f)
                            {
                                float u = ap / 0.55f;
                                float su = u * u * (3f - 2f * u);
                                rotDeg = (-8.5f + 12.8f * su) * kbDir;
                                tx = (-4.5f + 6.5f * su) * _dpiScale * kbDir;
                                ty = -3.0f * _dpiScale * (float)Math.Sin(u * Math.PI);
                            }
                            else
                            {
                                float u = (ap - 0.55f) / 0.45f;
                                float su = 1f - (1f - u) * (1f - u);
                                rotDeg = (4.3f * (1f - su)) * kbDir;
                                tx = (2.0f * (1f - su)) * _dpiScale * kbDir;
                            }
                            break;

                        case PetState.TypingPullSettle:
                            float sp = Clamp01((float)(_stateElapsedSec / Math.Max(0.1, _stateDurationSec)));
                            float settle = (float)(Math.Sin(sp * Math.PI * 2.0) * (1f - sp));
                            sy = 1.0f + 0.025f * settle;
                            sx = 1.0f - 0.015f * settle;
                            break;

                        case PetState.TypingNormal:
                            float tp = (float)Math.Sin(_globalTimeSec * 14.0);
                            sy = 1.0f + 0.012f * tp;
                            ty = -1.2f * _dpiScale * Math.Abs(tp);
                            break;

                        case PetState.TypingFrustrated:
                            float fr = (float)Math.Sin(_globalTimeSec * 5.0);
                            rotDeg = 3.2f * fr;
                            tx = 1.8f * _dpiScale * fr;
                            break;

                        case PetState.TypingFrantic:
                            tx = (float)Math.Sin(_globalTimeSec * 42.0) * 1.8f * _dpiScale;
                            ty = (float)Math.Abs(Math.Sin(_globalTimeSec * 36.0)) * -2.6f * _dpiScale;
                            sy = 1.0f + 0.025f * (float)Math.Sin(_globalTimeSec * 30.0);
                            rotDeg = 1.8f * (float)Math.Sin(_globalTimeSec * 28.0);
                            break;

                        case PetState.TypingHeadSlam:
                            if (_stateElapsedSec < 0.28)
                            {
                                float st = (float)_stateElapsedSec;
                                float damp = (float)Math.Exp(-st * 11.0);
                                ty = 12f * _dpiScale * damp * (float)Math.Cos(st * 28.0);
                                sy = 1.0f - 0.10f * damp * (float)Math.Sin(st * 22.0);
                                sx = 1.0f + 0.07f * damp * (float)Math.Sin(st * 22.0);
                            }
                            else sy = 1.0f + 0.008f * (float)Math.Sin(_globalTimeSec * 1.2);
                            break;

                        case PetState.TypingRecover:
                            double rcp = Math.Min(1.0, _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                            if (rcp < 0.42)
                            {
                                // Gentle tuck twist matching reverse keyboard arc
                                float tu = (float)(rcp / 0.42);
                                rotDeg = -5.5f * kbDir * (float)Math.Sin(tu * Math.PI);
                            }
                            else
                            {
                                float su = (float)((rcp - 0.42) / 0.58);
                                float shake = su < 0.6f ? (float)(Math.Sin(su * Math.PI * 5.0) * (1f - su / 0.6f)) : 0f;
                                rotDeg = 4.0f * shake;
                                tx = 1.8f * _dpiScale * shake;
                            }
                            break;

                        case PetState.PokeBelly:
                            float tickle = (float)Math.Sin(_globalTimeSec * 15.0);
                            float fadeT = (float)Math.Max(0.0, 1.0 - _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                            rotDeg = 6.5f * tickle * (0.4f + 0.6f * fadeT);
                            ty = -Math.Abs((float)Math.Sin(_globalTimeSec * 9.0)) * 6.0f * _dpiScale * (0.3f + 0.7f * fadeT);
                            sy = 1.0f + 0.04f * tickle * fadeT;
                            break;

                        case PetState.Petting:
                            float pt = (float)Math.Sin(_globalTimeSec * 5.6);
                            float pt2 = (float)Math.Sin(_globalTimeSec * 11.2);
                            rotDeg = 2.4f * pt;
                            sy = 0.985f + 0.022f * pt2;
                            sx = 1.015f - 0.018f * pt2;
                            break;

                        case PetState.Bounce:
                            double bp = Math.Min(1.0, _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                            ty = -(float)Math.Sin(bp * Math.PI) * 10f * _dpiScale;
                            sy = 1.0f + (float)Math.Sin(bp * Math.PI * 2.0) * 0.055f;
                            sx = 1.0f - (float)Math.Sin(bp * Math.PI * 2.0) * 0.04f;
                            break;

                        case PetState.Thirsty:
                            float th = (float)Math.Sin(_globalTimeSec * 2.8);
                            sy = 1.0f + 0.018f * th;
                            sx = 1.0f - 0.010f * th;
                            break;

                        case PetState.Dehydrated:
                            tx = 1.1f * _dpiScale * (float)Math.Sin(_globalTimeSec * 16.0) * (float)(0.5 + 0.5 * Math.Sin(_globalTimeSec * 2.0));
                            sy = 0.98f + 0.014f * (float)Math.Sin(_globalTimeSec * 2.2);
                            break;

                        case PetState.Pouring:
                            sy = _pourBasePose == PoseId.Dehydrated
                                ? (1.0f + 0.06f * (float)Math.Min(1.0, _stateElapsedSec / 1.1))
                                : (1.0f + 0.02f * (float)Math.Sin(_globalTimeSec * 7.5));
                            break;

                        case PetState.Drinking:
                            float lap = (float)Math.Sin(_globalTimeSec * 10.5);
                            sy = 0.985f + 0.026f * lap;
                            ty = 1.8f * _dpiScale * Math.Max(0f, lap);
                            rotDeg = 1.2f * lap;
                            break;

                        case PetState.DrinkDone:
                            double dd = Math.Min(1.0, _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                            float joy = (float)Math.Sin(dd * Math.PI * 3.0) * (1f - (float)dd * 0.5f);
                            ty = -Math.Abs(joy) * 5f * _dpiScale;
                            sy = 1.0f + 0.03f * joy;
                            rotDeg = 2.0f * (float)Math.Sin(dd * Math.PI * 2.0);
                            break;

                        case PetState.Sedentary:
                            float fg = (float)Math.Sin(_globalTimeSec * 4.5);
                            rotDeg = 3.2f * fg;
                            tx = 2.2f * _dpiScale * fg;
                            break;

                        case PetState.Stretching:
                            double st2 = Math.Min(1.0, _stateElapsedSec / Math.Max(0.1, _stateDurationSec));
                            float ease = (float)Math.Sin(st2 * Math.PI);
                            sx = 1.0f + 0.095f * ease;
                            sy = 1.0f - 0.045f * ease;
                            break;

                        case PetState.Rolling:
                            float rl = (float)Math.Sin(_globalTimeSec * 5.2);
                            rotDeg = 10.5f * rl;
                            tx = 3.5f * _dpiScale * rl;
                            ty = -Math.Abs(rl) * 2.5f * _dpiScale;
                            break;
                    }

                    if (sprite != null)
                    {
                        float pivotX = _catRect.Left + _catRect.Width * 0.5f + tx;
                        float pivotY = _catRect.Bottom - 6f * (_catRect.Height / 192f) + ty;
                        GraphicsState stState = g.Save();
                        g.TranslateTransform(pivotX, pivotY);
                        if (Math.Abs(rotDeg) > 0.01f) g.RotateTransform(rotDeg);
                        g.ScaleTransform(sx, sy);
                        g.DrawImage(sprite, new RectangleF(-_catRect.Width * 0.5f, -_catRect.Height + 6f * (_catRect.Height / 192f), _catRect.Width, _catRect.Height), new RectangleF(0, 0, sprite.Width, sprite.Height), GraphicsUnit.Pixel);
                        g.Restore(stState);
                    }
                }

                // Comic rustle motion lines behind shoulder during TypingReachBehind!
                if (_state == PetState.TypingReachBehind)
                {
                    DrawBehindRustleLines(g, kbDir);
                }

                // LAYER 3: Keyboard IN FRONT of cat (swinging down to paws or lifting up from paws!)
                if (drawKbFront && kbAlpha > 0.01f)
                {
                    DrawMiniMechKeyboard(g, kbPos.X, kbPos.Y, kbScale, kbAngle, kbAlpha, kbDir);
                }

                if (_state == PetState.Drinking) DrawBowlRipples(g, GetBowlScreenInCanvas(PoseId.DrinkLap));
                if (_state == PetState.Pouring) DrawWaterPouringAnimation(g, _pourBasePose, _stateElapsedSec, _stateDurationSec);

                DrawParticles(g);
                if (_bubbleAlpha > 0.01f && !string.IsNullOrEmpty(_bubbleText)) DrawSoftSpeechBubble(g, _bubbleText, _bubbleAlpha);
            }

            PushLayeredBitmap(_surface);
        }

        private void ComputePullArcKeyboard(
            float rawT,
            float dir,
            bool reverse,
            out PointF pos,
            out float scale,
            out float angleDeg,
            out float alpha,
            out bool behindCat)
        {
            float cx = _catRect.Left + _catRect.Width * 0.50f;
            float topY = _catRect.Top;
            float W = _catRect.Width;
            float H = _catRect.Height;

            // Start behind upper back/shoulder, arc high & outward, land right in front of paws
            PointF behindPt = new PointF(cx - dir * W * 0.05f, topY + H * 0.42f);
            PointF shoulderCtrl = new PointF(cx + dir * W * 0.52f, topY + H * 0.14f);
            PointF midApexPt = new PointF(cx + dir * W * 0.44f, topY + H * 0.46f);
            PointF frontCtrl = new PointF(cx + dir * W * 0.40f, topY + H * 0.72f);
            PointF landingPt = new PointF(cx + dir * W * 0.16f, topY + H * 0.81f);

            float t = reverse ? (1f - rawT) : rawT;
            alpha = 1.0f;

            if (t < 0.48f)
            {
                behindCat = true;
                float u = t / 0.48f;
                // Smooth ease-out as keyboard emerges from behind the back
                float eu = 1f - (1f - u) * (1f - u);
                float mu = 1f - eu;
                pos = new PointF(
                    mu * mu * behindPt.X + 2f * mu * eu * shoulderCtrl.X + eu * eu * midApexPt.X,
                    mu * mu * behindPt.Y + 2f * mu * eu * shoulderCtrl.Y + eu * eu * midApexPt.Y);
                scale = (0.40f + 0.40f * eu) * (_catDrawSize / 164f);
                angleDeg = (-52f + 38f * eu) * dir;
                if (u < 0.22f) alpha = u / 0.22f;
            }
            else
            {
                behindCat = false;
                float u = (t - 0.48f) / 0.52f;
                if (u < 0.72f)
                {
                    float su = u / 0.72f;
                    float eu = su * su * (3f - 2f * su);
                    float mu = 1f - eu;
                    pos = new PointF(
                        mu * mu * midApexPt.X + 2f * mu * eu * frontCtrl.X + eu * eu * landingPt.X,
                        mu * mu * midApexPt.Y + 2f * mu * eu * frontCtrl.Y + eu * eu * landingPt.Y);
                    scale = (0.80f + 0.20f * eu) * (_catDrawSize / 164f);
                    angleDeg = (-14f + 14f * eu) * dir;
                }
                else
                {
                    // Snappy damped landing bounce in front of paws!
                    float bu = (u - 0.72f) / 0.28f;
                    float bounceY = (float)(-Math.Abs(Math.Sin(bu * Math.PI * 1.5)) * (1f - bu) * 8.5f * _dpiScale);
                    pos = new PointF(landingPt.X, landingPt.Y + bounceY);
                    scale = (1.0f + 0.04f * (float)(Math.Sin(bu * Math.PI) * (1f - bu))) * (_catDrawSize / 164f);
                    angleDeg = 0f;
                }
            }
        }

        private void DrawBehindRustleLines(Graphics g, float dir)
        {
            float pulse = (float)Math.Abs(Math.Sin(_stateElapsedSec * 14.0));
            int alpha = (int)(90 + 110 * pulse);
            float bx = _catRect.Left + _catRect.Width * (dir > 0 ? 0.20f : 0.80f);
            float by = _catRect.Top + _catRect.Height * 0.46f;
            using (Pen p = new Pen(Color.FromArgb(alpha, 168, 148, 134), 1.8f * _dpiScale))
            {
                p.StartCap = LineCap.Round;
                p.EndCap = LineCap.Round;
                for (int i = 0; i < 3; i++)
                {
                    float ox = -dir * (4f + i * 4f) * _dpiScale;
                    float oy = (i - 1) * 7f * _dpiScale;
                    g.DrawLine(p, bx + ox, by + oy, bx + ox - dir * 7f * _dpiScale, by + oy - 4f * _dpiScale);
                }
            }
        }

        /// <summary>
        /// Draws a crisp miniature isometric-tilted white mechanical keyboard matching our kitten artwork.
        /// </summary>
        private void DrawMiniMechKeyboard(Graphics g, float cx, float cy, float scale, float angleDeg, float alpha, float dir)
        {
            int a = (int)Math.Round(Clamp01(alpha) * 255f);
            if (a <= 4) return;

            GraphicsState st = g.Save();
            g.TranslateTransform(cx, cy);
            g.RotateTransform(angleDeg);
            g.ScaleTransform(scale * _dpiScale, scale * _dpiScale);

            // Slight horizontal isometric skew matching kitten art perspective
            using (Matrix skew = new Matrix(1f, -0.07f * dir, 0.20f * dir, 0.90f, 0f, 0f))
            {
                g.MultiplyTransform(skew);
            }

            float kw = 66f;
            float kh = 24f;
            float x = -kw * 0.5f;
            float y = -kh * 0.5f;

            // Soft drop thickness (chassis base lip)
            RectangleF baseRect = new RectangleF(x, y + 3.8f, kw, kh);
            using (GraphicsPath bp = RoundRectF(baseRect, 5.0f))
            {
                using (SolidBrush bb = new SolidBrush(Color.FromArgb(a, 208, 201, 194))) g.FillPath(bb, bp);
                using (Pen outline = new Pen(Color.FromArgb((int)(a * 0.88f), 116, 98, 86), 1.35f)) g.DrawPath(outline, bp);
            }

            // Crisp warm-white top deck
            RectangleF deckRect = new RectangleF(x, y, kw, kh);
            using (GraphicsPath dp = RoundRectF(deckRect, 5.0f))
            {
                using (LinearGradientBrush fill = new LinearGradientBrush(deckRect, Color.FromArgb(a, 255, 254, 252), Color.FromArgb(a, 240, 235, 229), LinearGradientMode.Vertical))
                    g.FillPath(fill, dp);
                using (Pen outline = new Pen(Color.FromArgb((int)(a * 0.90f), 116, 98, 86), 1.35f)) g.DrawPath(outline, dp);
            }

            // 3 neat rows of tiny rounded keycaps + wide spacebar
            using (SolidBrush keyFill = new SolidBrush(Color.FromArgb(a, 255, 255, 255)))
            using (Pen keyEdge = new Pen(Color.FromArgb((int)(a * 0.55f), 166, 152, 140), 0.85f))
            {
                float padX = 4.5f;
                float padY = 3.5f;
                int cols = 10;
                float gap = 1.6f;
                float cellW = (kw - padX * 2f - gap * (cols - 1)) / cols;
                float cellH = 4.5f;

                for (int row = 0; row < 2; row++)
                {
                    float ky = y + padY + row * (cellH + gap);
                    for (int col = 0; col < cols; col++)
                    {
                        float kx = x + padX + col * (cellW + gap);
                        RectangleF kr = new RectangleF(kx, ky, cellW, cellH);
                        using (GraphicsPath kp = RoundRectF(kr, 1.1f))
                        {
                            g.FillPath(keyFill, kp);
                            g.DrawPath(keyEdge, kp);
                        }
                    }
                }
                // Bottom row: modifiers + spacebar + modifiers
                float by = y + padY + 2f * (cellH + gap);
                float[] widths = new float[] { 6.5f, 5.5f, 24.5f, 5.5f, 6.5f };
                float curX = x + padX + 0.4f;
                for (int i = 0; i < widths.Length; i++)
                {
                    RectangleF kr = new RectangleF(curX, by, widths[i], cellH);
                    using (GraphicsPath kp = RoundRectF(kr, 1.1f))
                    {
                        g.FillPath(keyFill, kp);
                        g.DrawPath(keyEdge, kp);
                    }
                    curX += widths[i] + 1.9f;
                }
            }

            g.Restore(st);
        }

        private static GraphicsPath RoundRectF(RectangleF r, float radius)
        {
            GraphicsPath p = new GraphicsPath();
            float d = radius * 2f;
            if (d > r.Width) d = r.Width;
            if (d > r.Height) d = r.Height;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        private void SpawnDustPuff(float cx, float cy, float dir)
        {
            for (int i = 0; i < 4; i++)
            {
                float vx = ((i < 2 ? -1f : 1f) * (18f + (float)_rng.NextDouble() * 18f) + dir * 6f) * _dpiScale;
                float vy = -(10f + (float)_rng.NextDouble() * 12f) * _dpiScale;
                SpawnParticle(ParticleKind.Dust, cx + (i - 1.5f) * 8f * _dpiScale, cy, vx, vy, 0.45f, (5.5f + (float)_rng.NextDouble() * 3.0f) * _dpiScale);
            }
        }

        private void DrawBowlRipples(Graphics g, PointF bowl)
        {
            float baseR = 9f * _dpiScale;
            for (int i = 0; i < 2; i++)
            {
                float t = (float)((_globalTimeSec * 1.4 + i * 0.5) % 1.0);
                float rx = baseR * (0.45f + t * 0.95f);
                float ry = rx * 0.36f;
                using (Pen p = new Pen(Color.FromArgb((int)((1f - t) * 140f), 235, 250, 255), 1.4f * _dpiScale))
                    g.DrawEllipse(p, bowl.X - rx, bowl.Y - ry, rx * 2f, ry * 2f);
            }
        }

        private void DrawWaterPouringAnimation(Graphics g, PoseId basePose, double elapsed, double total)
        {
            PointF bowl = GetBowlScreenInCanvas(basePose);
            bool bowlOnRight = basePose == PoseId.Dehydrated;
            float dir = bowlOnRight ? 1f : -1f;
            float enterP = Clamp01((float)(elapsed / 0.24));
            float exitP = elapsed > 1.05 ? Clamp01((float)((elapsed - 1.05) / 0.30)) : 0f;
            float vis = (1f - (1f - enterP) * (1f - enterP)) * (1f - exitP * exitP);
            if (vis <= 0.01f) return;

            float tiltAmount = 0f;
            if (elapsed >= 0.12 && elapsed <= 1.15)
            {
                tiltAmount = Clamp01((float)((elapsed - 0.12) / 0.18)) * (1f - (elapsed > 0.98 ? Clamp01((float)((elapsed - 0.98) / 0.17)) : 0f));
            }
            if (elapsed > 0.28)
            {
                float fill = Clamp01((float)((elapsed - 0.28) / 0.72));
                float wrx = (7f + 7.5f * fill) * _dpiScale;
                float wry = wrx * 0.36f;
                using (SolidBrush wb = new SolidBrush(Color.FromArgb((int)(vis * (110 + 75 * fill)), 135, 208, 246)))
                    g.FillEllipse(wb, bowl.X - wrx, bowl.Y - wry, wrx * 2f, wry * 2f);
                using (Pen rp = new Pen(Color.FromArgb((int)(vis * 180), 235, 250, 255), 1.1f * _dpiScale))
                {
                    float prx = wrx * (0.4f + 0.55f * (float)((elapsed * 3.0) % 1.0));
                    g.DrawEllipse(rp, bowl.X - prx, bowl.Y - prx * 0.36f, prx * 2f, prx * 0.72f);
                }
            }

            float px = bowl.X + dir * (40f + 16f * (1f - vis)) * _dpiScale;
            float py = bowl.Y - (56f + 12f * (1f - vis)) * _dpiScale;
            float angleDeg = bowlOnRight ? (12f + 42f * tiltAmount) : -(12f + 42f * tiltAmount);
            float scale = _dpiScale * (0.95f + 0.05f * vis);

            if (tiltAmount > 0.35f)
            {
                float streamVis = Math.Min(1f, (tiltAmount - 0.35f) / 0.35f) * vis;
                float spoutLocalX = bowlOnRight ? -18f * scale : 18f * scale;
                float spoutLocalY = -2f * scale;
                double rad = angleDeg * Math.PI / 180.0;
                PointF p0 = new PointF(px + (float)(spoutLocalX * Math.Cos(rad) - spoutLocalY * Math.Sin(rad)), py + (float)(spoutLocalX * Math.Sin(rad) + spoutLocalY * Math.Cos(rad)));
                PointF p1 = new PointF((p0.X + bowl.X) * 0.5f - dir * 2f * _dpiScale, p0.Y + 12f * _dpiScale);
                PointF p2 = new PointF(bowl.X, bowl.Y - 1f * _dpiScale);
                using (Pen outerStream = new Pen(Color.FromArgb((int)(streamVis * 165), 118, 200, 245), 5.0f * _dpiScale))
                { outerStream.StartCap = LineCap.Round; outerStream.EndCap = LineCap.Round; g.DrawBezier(outerStream, p0, p1, p2, p2); }
                using (Pen coreStream = new Pen(Color.FromArgb((int)(streamVis * 225), 215, 244, 255), 2.3f * _dpiScale))
                { coreStream.StartCap = LineCap.Round; coreStream.EndCap = LineCap.Round; g.DrawBezier(coreStream, p0, p1, p2, p2); }
                for (int i = 0; i < 3; i++)
                {
                    float u = (float)((elapsed * 3.8 + i * 0.33) % 1.0), mu = 1f - u, gr = 1.9f * _dpiScale;
                    using (SolidBrush gb = new SolidBrush(Color.FromArgb((int)(streamVis * 240), 255, 255, 255)))
                        g.FillEllipse(gb, mu * mu * p0.X + 2f * mu * u * p1.X + u * u * p2.X - gr, mu * mu * p0.Y + 2f * mu * u * p1.Y + u * u * p2.Y - gr, gr * 2f, gr * 2f);
                }
            }

            GraphicsState ps = g.Save();
            g.TranslateTransform(px, py);
            g.RotateTransform(angleDeg);
            g.ScaleTransform(bowlOnRight ? scale : -scale, scale);
            int alpha = (int)(vis * 245);
            using (Pen handlePen = new Pen(Color.FromArgb(alpha, 145, 198, 226), 3.6f)) { handlePen.StartCap = LineCap.Round; handlePen.EndCap = LineCap.Round; g.DrawArc(handlePen, 7f, -9f, 13f, 17f, -80f, 165f); }
            using (Pen handleOutline = new Pen(Color.FromArgb((int)(vis * 210), 108, 92, 82), 1.3f)) g.DrawArc(handleOutline, 7f, -9f, 13f, 17f, -80f, 165f);
            using (GraphicsPath body = new GraphicsPath())
            {
                body.AddClosedCurve(new PointF[] { new PointF(-19f, -4f), new PointF(-10f, -12f), new PointF(8f, -12f), new PointF(11f, -6f), new PointF(13f, 9f), new PointF(7f, 14f), new PointF(-9f, 14f), new PointF(-13f, 7f), new PointF(-11f, -2f) }, 0.25f);
                using (LinearGradientBrush fill = new LinearGradientBrush(new RectangleF(-20f, -14f, 36f, 30f), Color.FromArgb(alpha, 240, 250, 255), Color.FromArgb(alpha, 168, 218, 244), LinearGradientMode.Vertical)) g.FillPath(fill, body);
                using (SolidBrush hl = new SolidBrush(Color.FromArgb((int)(vis * 140), 255, 255, 255))) g.FillEllipse(hl, -6f, -5f, 6f, 13f);
                using (Pen outline = new Pen(Color.FromArgb((int)(vis * 215), 104, 90, 82), 1.45f)) { outline.LineJoin = LineJoin.Round; g.DrawPath(outline, body); }
            }
            using (SolidBrush emblem = new SolidBrush(Color.FromArgb((int)(vis * 185), 105, 182, 232)))
                g.FillClosedCurve(emblem, new PointF[] { new PointF(2f, -2f), new PointF(5.5f, 4f), new PointF(2f, 7.5f), new PointF(-1.5f, 4f) }, FillMode.Winding, 0.45f);
            g.Restore(ps);
        }

        private void DrawSoftSpeechBubble(Graphics g, string text, float alphaFactor)
        {
            using (Font font = new Font("Microsoft YaHei UI", 9.0f * _dpiScale, FontStyle.Regular, GraphicsUnit.Pixel))
            {
                SizeF textSize = g.MeasureString(text, font);
                float padX = 11f * _dpiScale, padY = 6f * _dpiScale;
                float bw = Math.Min(Width - 12f * _dpiScale, textSize.Width + padX * 2f);
                float bh = textSize.Height + padY * 2f;
                float bx = (Width - bw) * 0.5f, tailH = 6.5f * _dpiScale;
                float by = Math.Max(4f * _dpiScale, _catRect.Top - bh - tailH + 14f * _dpiScale);
                using (GraphicsPath path = CreateBubblePath(bx, by, bw, bh, bh * 0.48f, tailH))
                {
                    using (SolidBrush bg = new SolidBrush(Color.FromArgb((int)Math.Round(215 * alphaFactor), 255, 251, 245))) g.FillPath(bg, path);
                    using (Pen border = new Pen(Color.FromArgb((int)Math.Round(98 * alphaFactor), 196, 178, 160), Math.Max(1.0f, 1.0f * _dpiScale))) g.DrawPath(border, path);
                    using (SolidBrush fg = new SolidBrush(Color.FromArgb((int)Math.Round(230 * alphaFactor), 108, 92, 82)))
                    using (StringFormat sf = new StringFormat()) { sf.Alignment = StringAlignment.Center; sf.LineAlignment = StringAlignment.Center; g.DrawString(text, font, fg, new RectangleF(bx, by + 0.5f * _dpiScale, bw, bh), sf); }
                }
            }
        }

        private static GraphicsPath CreateBubblePath(float x, float y, float w, float h, float r, float tailH)
        {
            if (r > h * 0.5f) r = h * 0.5f;
            if (r > w * 0.5f) r = w * 0.5f;
            float d = r * 2f, cx = x + w * 0.5f, tailW = tailH * 1.15f;
            GraphicsPath p = new GraphicsPath();
            p.AddArc(x, y, d, d, 180, 90);
            p.AddArc(x + w - d, y, d, d, 270, 90);
            p.AddArc(x + w - d, y + h - d, d, d, 0, 90);
            p.AddLine(cx + tailW * 0.5f, y + h, cx, y + h + tailH);
            p.AddLine(cx, y + h + tailH, cx - tailW * 0.5f, y + h);
            p.AddArc(x, y + h - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        private void ClearParticles() { for (int i = 0; i < _particles.Length; i++) _particles[i].Active = false; }

        private void SpawnParticle(ParticleKind kind, float x, float y, float vx, float vy, float life, float size)
        {
            for (int i = 0; i < _particles.Length; i++)
            {
                if (!_particles[i].Active)
                {
                    _particles[i].Active = true;
                    _particles[i].Kind = kind;
                    _particles[i].X = x; _particles[i].Y = y;
                    _particles[i].Vx = vx; _particles[i].Vy = vy;
                    _particles[i].Age = 0f; _particles[i].Life = life;
                    _particles[i].Size = size;
                    _particles[i].SwayPhase = (float)(_rng.NextDouble() * Math.PI * 2.0);
                    return;
                }
            }
        }

        private void SpawnPetBurst()
        {
            for (int i = 0; i < 3; i++)
                SpawnParticle(ParticleKind.Heart, _catRect.Left + _catRect.Width * (0.28f + i * 0.22f), _catRect.Top + _catRect.Height * (0.24f - (i % 2) * 0.06f), (i - 1) * 8f * _dpiScale, -(22f + i * 4f) * _dpiScale, 1.35f, 9.5f * _dpiScale);
        }

        private void SpawnSparkleBurst(float cx, float cy, int count)
        {
            for (int i = 0; i < count; i++)
            {
                float angle = (float)(_rng.NextDouble() * Math.PI * 2.0);
                float spd = (12f + (float)_rng.NextDouble() * 18f) * _dpiScale;
                SpawnParticle(ParticleKind.Sparkle, cx + (float)Math.Cos(angle) * 8f * _dpiScale, cy + (float)Math.Sin(angle) * 6f * _dpiScale, (float)Math.Cos(angle) * spd, (float)Math.Sin(angle) * spd - 8f * _dpiScale, 0.85f + (float)_rng.NextDouble() * 0.35f, (6.5f + (float)_rng.NextDouble() * 3.5f) * _dpiScale);
            }
        }

        private bool UpdateParticles(double dt)
        {
            bool any = false;
            float fdt = (float)dt;
            for (int i = 0; i < _particles.Length; i++)
            {
                if (!_particles[i].Active) continue;
                _particles[i].Age += fdt;
                if (_particles[i].Age >= _particles[i].Life) { _particles[i].Active = false; continue; }
                any = true;
                _particles[i].X += _particles[i].Vx * fdt;
                _particles[i].Y += _particles[i].Vy * fdt;
                if (_particles[i].Kind == ParticleKind.WaterDrop) _particles[i].Vy += 110f * _dpiScale * fdt;
                else if (_particles[i].Kind == ParticleKind.Dust) { _particles[i].Vx *= 0.90f; _particles[i].Vy *= 0.92f; }
                else if (_particles[i].Kind == ParticleKind.Heart || _particles[i].Kind == ParticleKind.Zzz)
                    _particles[i].X += (float)Math.Sin(_particles[i].Age * 4.2f + _particles[i].SwayPhase) * 9f * _dpiScale * fdt;
            }
            return any;
        }

        private void DrawParticles(Graphics g)
        {
            for (int i = 0; i < _particles.Length; i++)
            {
                Particle p = _particles[i];
                if (!p.Active) continue;
                float t = p.Age / p.Life;
                float a = Math.Max(0f, Math.Min(1f, Math.Min(t / 0.18f, (1f - t) / 0.38f)));
                int alpha = (int)Math.Round(a * 215f);
                if (alpha <= 2) continue;
                switch (p.Kind)
                {
                    case ParticleKind.Heart: DrawHeart(g, p.X, p.Y, p.Size, Color.FromArgb(alpha, 240, 150, 166)); break;
                    case ParticleKind.Zzz:
                        using (Font f = new Font("Microsoft YaHei UI", p.Size, FontStyle.Bold, GraphicsUnit.Pixel))
                        using (SolidBrush b = new SolidBrush(Color.FromArgb((int)(alpha * 0.78f), 152, 160, 188))) g.DrawString("Z", f, b, p.X, p.Y);
                        break;
                    case ParticleKind.Note:
                        using (Font f = new Font("Microsoft YaHei UI", p.Size * 1.2f, FontStyle.Regular, GraphicsUnit.Pixel))
                        using (SolidBrush b = new SolidBrush(Color.FromArgb(alpha, 224, 152, 178))) g.DrawString("♪", f, b, p.X, p.Y);
                        break;
                    case ParticleKind.Sparkle: DrawSparkle(g, p.X, p.Y, p.Size * (0.7f + 0.35f * (1f - t)), Color.FromArgb(alpha, 252, 214, 128)); break;
                    case ParticleKind.WaterDrop:
                        float r = p.Size * 0.5f;
                        using (SolidBrush b = new SolidBrush(Color.FromArgb(alpha, 130, 206, 246))) g.FillEllipse(b, p.X - r, p.Y - r, r * 2f, r * 2f);
                        break;
                    case ParticleKind.Dust:
                        float dr = p.Size * (0.55f + 0.45f * t);
                        using (SolidBrush b = new SolidBrush(Color.FromArgb((int)(alpha * 0.55f), 226, 218, 208))) g.FillEllipse(b, p.X - dr, p.Y - dr * 0.7f, dr * 2f, dr * 1.4f);
                        break;
                    case ParticleKind.Sweat: DrawSweatDrop(g, p.X, p.Y, p.Size, alpha); break;
                    case ParticleKind.Swirl: DrawDizzySwirl(g, p.X, p.Y, p.Size, p.Age * 5f, alpha); break;
                }
            }
        }

        private static void DrawDizzySwirl(Graphics g, float cx, float cy, float radius, float spin, int alpha)
        {
            using (Pen pen = new Pen(Color.FromArgb((int)(alpha * 0.85f), 168, 156, 174), 1.4f))
            {
                pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round;
                PointF[] pts = new PointF[16];
                for (int i = 0; i < pts.Length; i++)
                {
                    float u = (float)i / (pts.Length - 1);
                    float ang = spin + u * (float)(Math.PI * 3.1);
                    float rr = radius * (0.15f + 0.85f * u);
                    pts[i] = new PointF(cx + (float)Math.Cos(ang) * rr, cy + (float)Math.Sin(ang) * rr * 0.6f);
                }
                g.DrawCurve(pen, pts);
            }
        }

        private static void DrawHeart(Graphics g, float cx, float cy, float size, Color color)
        {
            float s = size * 0.5f;
            using (GraphicsPath hp = new GraphicsPath())
            {
                hp.AddBezier(cx, cy + s * 0.85f, cx - s * 1.2f, cy + s * 0.1f, cx - s * 1.05f, cy - s * 0.95f, cx, cy - s * 0.25f);
                hp.AddBezier(cx, cy - s * 0.25f, cx + s * 1.05f, cy - s * 0.95f, cx + s * 1.2f, cy + s * 0.1f, cx, cy + s * 0.85f);
                using (SolidBrush b = new SolidBrush(color)) g.FillPath(b, hp);
            }
        }

        private static void DrawSparkle(Graphics g, float cx, float cy, float r, Color color)
        {
            float inner = r * 0.28f;
            using (SolidBrush b = new SolidBrush(color))
                g.FillPolygon(b, new PointF[] { new PointF(cx, cy - r), new PointF(cx + inner, cy - inner), new PointF(cx + r, cy), new PointF(cx + inner, cy + inner), new PointF(cx, cy + r), new PointF(cx - inner, cy + inner), new PointF(cx - r, cy), new PointF(cx - inner, cy - inner) });
        }

        private static void DrawSweatDrop(Graphics g, float cx, float cy, float size, int alpha)
        {
            float s = size * 0.5f;
            using (GraphicsPath dp = new GraphicsPath())
            {
                dp.AddClosedCurve(new PointF[] { new PointF(cx, cy - s * 1.15f), new PointF(cx + s * 0.78f, cy + s * 0.2f), new PointF(cx, cy + s * 0.95f), new PointF(cx - s * 0.78f, cy + s * 0.2f) }, 0.4f);
                using (SolidBrush b = new SolidBrush(Color.FromArgb(alpha, 150, 208, 245))) g.FillPath(b, dp);
                using (Pen p = new Pen(Color.FromArgb((int)(alpha * 0.8f), 255, 255, 255), 1.0f)) g.DrawArc(p, cx - s * 0.4f, cy - s * 0.1f, s * 0.45f, s * 0.55f, 120f, 110f);
            }
        }

        private void PushLayeredBitmap(Bitmap bmp)
        {
            IntPtr screenDc = IntPtr.Zero, memDc = IntPtr.Zero, hBitmap = IntPtr.Zero, oldBitmap = IntPtr.Zero;
            try
            {
                screenDc = NativeMethods.GetDC(IntPtr.Zero);
                memDc = NativeMethods.CreateCompatibleDC(screenDc);
                hBitmap = bmp.GetHbitmap(Color.FromArgb(0));
                oldBitmap = NativeMethods.SelectObject(memDc, hBitmap);
                NativeMethods.SIZE size = new NativeMethods.SIZE(bmp.Width, bmp.Height);
                NativeMethods.POINT ptSrc = new NativeMethods.POINT(0, 0);
                NativeMethods.POINT topPos = new NativeMethods.POINT(Left, Top);
                NativeMethods.BLENDFUNCTION blend = new NativeMethods.BLENDFUNCTION();
                blend.BlendOp = NativeMethods.AC_SRC_OVER;
                blend.BlendFlags = 0;
                blend.SourceConstantAlpha = 255;
                blend.AlphaFormat = NativeMethods.AC_SRC_ALPHA;
                NativeMethods.UpdateLayeredWindow(Handle, screenDc, ref topPos, ref size, memDc, ref ptSrc, 0, ref blend, NativeMethods.ULW_ALPHA);
            }
            finally
            {
                if (memDc != IntPtr.Zero && oldBitmap != IntPtr.Zero) NativeMethods.SelectObject(memDc, oldBitmap);
                if (hBitmap != IntPtr.Zero) NativeMethods.DeleteObject(hBitmap);
                if (memDc != IntPtr.Zero) NativeMethods.DeleteDC(memDc);
                if (screenDc != IntPtr.Zero) NativeMethods.ReleaseDC(IntPtr.Zero, screenDc);
            }
        }

        private static float Clamp01(float v) { return v < 0f ? 0f : (v > 1f ? 1f : v); }

        // === Mouse interactions ===

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left)
            {
                _freezeAnim = false;
                _mouseDown = true;
                _dragging = false;
                _mouseDownScreen = Cursor.Position;
                _prevDragScreenX = _mouseDownScreen.X;
                _dragStartWinPos = Location;
                ResetVerticalPetting();
            }
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (_mouseDown)
            {
                Point cur = Cursor.Position;
                int dx = cur.X - _mouseDownScreen.X;
                int dy = cur.Y - _mouseDownScreen.Y;
                float threshold = 6f * _dpiScale;
                if (!_dragging && (dx * dx + dy * dy) >= threshold * threshold)
                {
                    _dragging = true;
                    _singleClickTimer.Stop();
                    if (_settings.Style == PetStyle.StyleA)
                    {
                        ClearParticles();
                        _reminderAutoHideEnabled = false;
                        _danglingAngle = 0f;
                        _danglingAngVel = 0f;
                        EnterState(PetState.Dangling, 0, "被拎起来啦喵！");
                    }
                }
                if (_dragging)
                {
                    int stepX = cur.X - _prevDragScreenX;
                    _prevDragScreenX = cur.X;
                    if (_state == PetState.Dangling)
                    {
                        _danglingAngVel -= stepX * 1.45f;
                        if (_danglingAngVel > 160f) _danglingAngVel = 160f;
                        if (_danglingAngVel < -160f) _danglingAngVel = -160f;
                    }
                    int nx = _dragStartWinPos.X + dx;
                    int ny = _dragStartWinPos.Y + dy;
                    NativeMethods.SetWindowPos(Handle, NativeMethods.HWND_TOPMOST, nx, ny, 0, 0, NativeMethods.SWP_NOSIZE | NativeMethods.SWP_NOACTIVATE);
                    Location = new Point(nx, ny);
                }
                return;
            }

            bool overPetZone = e.X >= _catRect.Left && e.X <= _catRect.Right && e.Y >= _catRect.Top && e.Y <= _catRect.Top + _catRect.Height * 0.85f;
            if (!overPetZone) { ResetVerticalPetting(); return; }

            bool canPet = _state == PetState.Idle || _state == PetState.Sleep || _state == PetState.SleepYawn || _state == PetState.TypingNormal || _state == PetState.Petting || _state == PetState.Bounce;
            if (!canPet) { ResetVerticalPetting(); return; }

            if (!_hasLastHoverPt) { _hasLastHoverPt = true; _lastHoverPt = e.Location; return; }
            float ady = Math.Abs(e.Y - _lastHoverPt.Y);
            _lastHoverPt = e.Location;
            if (ady < 1.0f || ady > 60f * _dpiScale) return;

            if (_state == PetState.Petting) { _lastPetMoveGlobalSec = _globalTimeSec; return; }

            if (!_petVertTracking || (_globalTimeSec - _petVertLastMoveSec) > 0.45)
            {
                _petVertTracking = true;
                _petVertStartSec = _globalTimeSec;
                _petVertCumDy = 0f;
            }
            _petVertLastMoveSec = _globalTimeSec;
            _petVertCumDy += ady;

            if ((_globalTimeSec - _petVertStartSec) >= 1.0 && _petVertCumDy >= 40f * _dpiScale)
            {
                _prePetState = _state == PetState.Bounce ? PetState.Idle : _state;
                _lastPetMoveGlobalSec = _globalTimeSec;
                _petVertTracking = false;
                _petVertCumDy = 0f;
                EnterState(PetState.Petting, 0, "呼噜呼噜～");
                SpawnPetBurst();
            }
        }

        private void ResetVerticalPetting() { _hasLastHoverPt = false; _petVertTracking = false; _petVertCumDy = 0f; }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); ResetVerticalPetting(); }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (e.Button != MouseButtons.Left || !_mouseDown) return;
            _mouseDown = false;
            if (_dragging)
            {
                _dragging = false;
                ClampWindowToWorkingArea();
                Action<int, int> h = PositionSaved;
                if (h != null) h(Left, Top);
                if (_state == PetState.Dangling) EnterState(PetState.Bounce, 0.45, "");
                return;
            }

            long nowTick = Environment.TickCount;
            long delta = unchecked(nowTick - _lastLeftClickTickMs);
            bool isDouble = _lastLeftClickTickMs != 0 && delta > 0 && delta <= SystemInformation.DoubleClickTime;
            _lastLeftClickTickMs = isDouble ? 0 : nowTick;

            if (isDouble) { _singleClickTimer.Stop(); Action dash = OpenDashboardRequested; if (dash != null) dash(); return; }
            if (_state == PetState.Thirsty || _state == PetState.Dehydrated) { StartPourAndDrink(); return; }
            if (_state == PetState.Sedentary) { StartStretchAndRoll(); return; }

            _pendingClickClientPt = e.Location;
            _singleClickTimer.Stop();
            _singleClickTimer.Start();
        }

        private void OnSingleClickTimerTick(object sender, EventArgs e)
        {
            _singleClickTimer.Stop();
            if (_state == PetState.Idle && _settings.Style == PetStyle.StyleA)
            {
                float nx = (_pendingClickClientPt.X - _catRect.Left) / (float)Math.Max(1, _catRect.Width);
                float ny = (_pendingClickClientPt.Y - _catRect.Top) / (float)Math.Max(1, _catRect.Height);
                if (nx >= 0.28f && nx <= 0.72f && ny >= 0.56f && ny <= 0.86f) { TriggerPokeBelly(); return; }
            }
            if (_state == PetState.Idle || _state == PetState.Sleep || _state == PetState.TypingNormal || _state == PetState.Petting) TriggerIdleBounce();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _animTimer.Stop();
                _animTimer.Dispose();
                _singleClickTimer.Stop();
                _singleClickTimer.Dispose();
                if (_surface != null) { _surface.Dispose(); _surface = null; }
            }
            base.Dispose(disposing);
        }
    }
}
