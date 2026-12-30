using System;
using System.Diagnostics;
using System.Drawing;
using System.Text;
using System.Windows.Forms;
using Microsoft.Win32;

namespace WaterBuddy
{
    internal sealed class ActivityMonitor : IDisposable
    {
        private bool _isSitting;
        private bool _pausedBySystem;
        private DateTime _sessionStartUtc;
        private DateTime _lastPollUtc;
        private bool _disposed;

        public bool IsSitting
        {
            get { return _isSitting && !_pausedBySystem; }
        }

        public TimeSpan CurrentSittingDuration
        {
            get
            {
                if (!_isSitting || _pausedBySystem) return TimeSpan.Zero;
                TimeSpan elapsed = DateTime.UtcNow - _sessionStartUtc;
                return elapsed < TimeSpan.Zero ? TimeSpan.Zero : elapsed;
            }
        }

        public ActivityMonitor()
        {
            _lastPollUtc = DateTime.UtcNow;
            SystemEvents.SessionSwitch += OnSessionSwitch;
            SystemEvents.PowerModeChanged += OnPowerModeChanged;
        }

        private void OnSessionSwitch(object sender, SessionSwitchEventArgs e)
        {
            if (e.Reason == SessionSwitchReason.SessionLock ||
                e.Reason == SessionSwitchReason.SessionLogoff ||
                e.Reason == SessionSwitchReason.ConsoleDisconnect ||
                e.Reason == SessionSwitchReason.RemoteDisconnect)
            {
                _pausedBySystem = true;
                ResetSession();
            }
            else if (e.Reason == SessionSwitchReason.SessionUnlock ||
                     e.Reason == SessionSwitchReason.SessionLogon ||
                     e.Reason == SessionSwitchReason.ConsoleConnect ||
                     e.Reason == SessionSwitchReason.RemoteConnect)
            {
                _pausedBySystem = false;
                _lastPollUtc = DateTime.UtcNow;
                ResetSession();
            }
        }

        private void OnPowerModeChanged(object sender, PowerModeChangedEventArgs e)
        {
            if (e.Mode == PowerModes.Suspend)
            {
                _pausedBySystem = true;
                ResetSession();
            }
            else if (e.Mode == PowerModes.Resume)
            {
                _pausedBySystem = false;
                _lastPollUtc = DateTime.UtcNow;
                ResetSession();
            }
        }

        public void ResetSession()
        {
            _isSitting = false;
            _sessionStartUtc = DateTime.MinValue;
        }

        public bool PollAndCheckSedentary(TimeSpan sedentaryThreshold, TimeSpan awayThreshold)
        {
            DateTime now = DateTime.UtcNow;

            if (_pausedBySystem)
            {
                _lastPollUtc = now;
                return false;
            }

            // Guard against missed sleep/hibernate events via large wall-clock jump.
            if (now - _lastPollUtc > awayThreshold)
            {
                ResetSession();
            }
            _lastPollUtc = now;

            uint idleMs = NativeMethods.GetIdleMilliseconds();
            TimeSpan idleSpan = TimeSpan.FromMilliseconds(idleMs);

            if (idleSpan >= awayThreshold)
            {
                ResetSession();
                return false;
            }

            if (!_isSitting)
            {
                _isSitting = true;
                _sessionStartUtc = now - idleSpan;
            }

            TimeSpan sitting = now - _sessionStartUtc;
            if (sitting >= sedentaryThreshold)
            {
                _sessionStartUtc = now;
                return true;
            }

            return false;
        }

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            SystemEvents.SessionSwitch -= OnSessionSwitch;
            SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        }
    }

    internal static class FullscreenDetector
    {
        private static readonly uint CurrentProcessId = (uint)Process.GetCurrentProcess().Id;

        public static bool IsFullscreenActive()
        {
            try
            {
                int state;
                int hr = NativeMethods.SHQueryUserNotificationState(out state);
                if (hr == 0)
                {
                    if (state == NativeMethods.QUNS_RUNNING_D3D_FULL_SCREEN ||
                        state == NativeMethods.QUNS_PRESENTATION_MODE)
                    {
                        return true;
                    }
                }
            }
            catch
            {
            }

            return IsForegroundWindowCoveringMonitor();
        }

        private static bool IsForegroundWindowCoveringMonitor()
        {
            try
            {
                IntPtr fg = NativeMethods.GetForegroundWindow();
                if (fg == IntPtr.Zero) return false;
                if (fg == NativeMethods.GetDesktopWindow() || fg == NativeMethods.GetShellWindow()) return false;
                if (!NativeMethods.IsWindowVisible(fg) || NativeMethods.IsIconic(fg)) return false;

                uint pid;
                NativeMethods.GetWindowThreadProcessId(fg, out pid);
                if (pid == CurrentProcessId) return false;

                StringBuilder sb = new StringBuilder(128);
                NativeMethods.GetClassName(fg, sb, sb.Capacity);
                string cls = sb.ToString();
                if (cls == "Progman" ||
                    cls == "WorkerW" ||
                    cls == "Shell_TrayWnd" ||
                    cls == "Shell_SecondaryTrayWnd" ||
                    cls == "MultitaskingViewFrame" ||
                    cls == "Windows.UI.Core.CoreWindow")
                {
                    return false;
                }

                NativeMethods.RECT rect;
                if (!NativeMethods.GetWindowRect(fg, out rect)) return false;

                int w = rect.Right - rect.Left;
                int h = rect.Bottom - rect.Top;
                if (w < 200 || h < 200) return false;

                Rectangle monitor = Screen.FromHandle(fg).Bounds;
                return rect.Left <= monitor.Left &&
                       rect.Top <= monitor.Top &&
                       rect.Right >= monitor.Right &&
                       rect.Bottom >= monitor.Bottom;
            }
            catch
            {
                return false;
            }
        }
    }
}
