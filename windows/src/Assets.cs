using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

namespace WaterBuddy
{
    internal sealed class Assets : IDisposable
    {
        private static readonly string[] PoseFileNames = new string[]
        {
            "idle", "thirsty", "typing_a", "typing_b", "pet_happy", "sleep",
            "drink_lap", "drink_done", "dehydrated", "sedentary_fidget", "stretch", "roll",
            "yawn", "pull_keyboard", "typing_frustrated", "typing_frantic", "head_slam",
            "dangling", "poke_belly"
        };

        private const int StyleBPoseCount = 17;

        private readonly List<CatBreed> _availableBreeds;
        private readonly HashSet<string> _availablePacks;
        private readonly Dictionary<CatBreed, Icon> _breedIcons;
        private readonly Bitmap[] _poses;
        private CatBreed _currentBreed;
        private PetStyle _currentStyle;
        private Cursor _petCursor;
        private IntPtr _petCursorHandle;
        private bool _disposed;

        public IList<CatBreed> AvailableBreeds { get { return _availableBreeds; } }
        public CatBreed CurrentBreed { get { return _currentBreed; } }
        public PetStyle CurrentStyle { get { return _currentStyle; } }
        public Icon TrayIcon { get { return GetBreedIcon(_currentBreed); } }
        public Cursor PetHandCursor { get { return _petCursor; } }

        public Assets(CatBreed initialBreed, PetStyle initialStyle)
        {
            _availablePacks = DetectAvailablePacks();
            _availableBreeds = DetectAvailableBreeds(_availablePacks);
            _breedIcons = new Dictionary<CatBreed, Icon>();
            _poses = new Bitmap[PoseFileNames.Length];

            _currentBreed = IsBreedAvailable(initialBreed) ? initialBreed : (_availableBreeds.Count > 0 ? _availableBreeds[0] : CatBreed.Siamese);
            _currentStyle = ResolveAvailableStyle(_currentBreed, initialStyle);

            LoadAllBreedIcons();
            _petCursor = BuildCuteHandCursor(out _petCursorHandle);
            LoadActivePack(_currentBreed, _currentStyle);
        }

        public static string GetBreedKey(CatBreed breed)
        {
            if (breed == CatBreed.British) return "british";
            if (breed == CatBreed.Ragdoll) return "ragdoll";
            return "siamese";
        }

        public static string GetBreedDisplayName(CatBreed breed)
        {
            if (breed == CatBreed.British) return "英短蓝猫";
            if (breed == CatBreed.Ragdoll) return "小布偶";
            return "小暹罗";
        }

        public bool IsBreedAvailable(CatBreed breed)
        {
            return _availableBreeds.Contains(breed);
        }

        public bool IsStyleAvailable(CatBreed breed, PetStyle style)
        {
            string sKey = style == PetStyle.StyleB ? "style_b" : "style_a";
            return _availablePacks.Contains(GetBreedKey(breed) + ":" + sKey);
        }

        public PetStyle ResolveAvailableStyle(CatBreed breed, PetStyle desired)
        {
            if (IsStyleAvailable(breed, desired)) return desired;
            PetStyle other = desired == PetStyle.StyleB ? PetStyle.StyleA : PetStyle.StyleB;
            if (IsStyleAvailable(breed, other)) return other;
            return PetStyle.StyleA;
        }

        public Icon GetBreedIcon(CatBreed breed)
        {
            Icon ic;
            if (_breedIcons.TryGetValue(breed, out ic) && ic != null) return ic;
            if (_breedIcons.TryGetValue(CatBreed.Siamese, out ic) && ic != null) return ic;
            return SystemIcons.Application;
        }

        public Bitmap GetPose(PoseId pose)
        {
            int idx = (int)pose;
            if (idx < 0 || idx >= _poses.Length) return _poses[0];
            return _poses[idx] ?? _poses[0];
        }

        /// <summary>
        /// Strictly lazy-loads ONLY the active (Breed, Style) pack and immediately disposes the previous pack.
        /// </summary>
        public void SwitchPack(CatBreed newBreed, PetStyle newStyle)
        {
            if (_disposed) return;
            if (!IsBreedAvailable(newBreed)) newBreed = _availableBreeds.Count > 0 ? _availableBreeds[0] : CatBreed.Siamese;
            newStyle = ResolveAvailableStyle(newBreed, newStyle);
            if (newBreed == _currentBreed && newStyle == _currentStyle && _poses[0] != null) return;

            DisposePoseBitmaps();
            _currentBreed = newBreed;
            _currentStyle = newStyle;
            LoadActivePack(newBreed, newStyle);

            GC.Collect(0, GCCollectionMode.Optimized);
        }

        /// <summary>
        /// Returns keyboard pull-arc side per (Breed, Style): +1f = right side, -1f = left side.
        /// </summary>
        public float GetKeyboardSide()
        {
            if (_currentBreed == CatBreed.Siamese && _currentStyle == PetStyle.StyleA)
            {
                return 1f;
            }
            // Siamese Style B, Ragdoll Style A/B, and British default have keyboard on the left side.
            return -1f;
        }

        public PointF GetBowlAnchor(PoseId pose)
        {
            if (_currentBreed == CatBreed.Ragdoll)
            {
                if (pose == PoseId.Thirsty)
                    return _currentStyle == PetStyle.StyleB ? new PointF(0.245f, 0.795f) : new PointF(0.255f, 0.805f);
                if (pose == PoseId.Dehydrated)
                    return _currentStyle == PetStyle.StyleB ? new PointF(0.73f, 0.79f) : new PointF(0.755f, 0.79f);
                if (pose == PoseId.DrinkLap)
                    return _currentStyle == PetStyle.StyleB ? new PointF(0.75f, 0.79f) : new PointF(0.755f, 0.79f);
                return new PointF(0.50f, 0.80f);
            }
            if (_currentBreed == CatBreed.British)
            {
                if (pose == PoseId.Thirsty) return new PointF(0.255f, 0.80f);
                if (pose == PoseId.Dehydrated) return new PointF(0.73f, 0.79f);
                if (pose == PoseId.DrinkLap) return new PointF(0.75f, 0.79f);
                return new PointF(0.50f, 0.80f);
            }
            // Siamese (exact verified anchors)
            if (pose == PoseId.Thirsty)
                return _currentStyle == PetStyle.StyleB ? new PointF(0.245f, 0.795f) : new PointF(0.265f, 0.815f);
            if (pose == PoseId.Dehydrated)
                return _currentStyle == PetStyle.StyleB ? new PointF(0.695f, 0.79f) : new PointF(0.735f, 0.79f);
            if (pose == PoseId.DrinkLap)
                return _currentStyle == PetStyle.StyleB ? new PointF(0.775f, 0.785f) : new PointF(0.73f, 0.785f);
            return new PointF(0.50f, 0.80f);
        }

        private static HashSet<string> DetectAvailablePacks()
        {
            HashSet<string> packs = new HashSet<string>();
            Assembly asm = Assembly.GetExecutingAssembly();
            HashSet<string> resSet = new HashSet<string>(asm.GetManifestResourceNames());
            CatBreed[] all = new CatBreed[] { CatBreed.Siamese, CatBreed.British, CatBreed.Ragdoll };
            string[] styles = new string[] { "style_a", "style_b" };
            for (int i = 0; i < all.Length; i++)
            {
                string key = GetBreedKey(all[i]);
                for (int j = 0; j < styles.Length; j++)
                {
                    if (resSet.Contains("WaterBuddy.res." + key + "." + styles[j] + ".idle.png"))
                        packs.Add(key + ":" + styles[j]);
                }
            }
            return packs;
        }

        private static List<CatBreed> DetectAvailableBreeds(HashSet<string> packs)
        {
            List<CatBreed> list = new List<CatBreed>();
            CatBreed[] all = new CatBreed[] { CatBreed.Siamese, CatBreed.British, CatBreed.Ragdoll };
            for (int i = 0; i < all.Length; i++)
            {
                string key = GetBreedKey(all[i]);
                if (packs.Contains(key + ":style_a") || packs.Contains(key + ":style_b"))
                {
                    list.Add(all[i]);
                }
            }
            return list;
        }

        private void LoadAllBreedIcons()
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            for (int i = 0; i < _availableBreeds.Count; i++)
            {
                CatBreed b = _availableBreeds[i];
                string resName = "WaterBuddy.res.icon." + GetBreedKey(b) + ".ico";
                try
                {
                    using (Stream s = asm.GetManifestResourceStream(resName))
                    {
                        if (s != null) _breedIcons[b] = new Icon(s);
                    }
                }
                catch
                {
                }
            }
        }

        private void LoadActivePack(CatBreed breed, PetStyle style)
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            string bKey = GetBreedKey(breed);
            string sKey = style == PetStyle.StyleB ? "style_b" : "style_a";
            int count = style == PetStyle.StyleB ? StyleBPoseCount : PoseFileNames.Length;

            for (int i = 0; i < count; i++)
            {
                string resName = "WaterBuddy.res." + bKey + "." + sKey + "." + PoseFileNames[i] + ".png";
                using (Stream s = asm.GetManifestResourceStream(resName))
                {
                    if (s == null) { _poses[i] = CreateFallbackPose(); continue; }
                    using (Bitmap raw = new Bitmap(s))
                    {
                        Bitmap pargb = new Bitmap(raw.Width, raw.Height, PixelFormat.Format32bppPArgb);
                        using (Graphics g = Graphics.FromImage(pargb))
                        {
                            g.CompositingMode = CompositingMode.SourceCopy;
                            g.DrawImageUnscaled(raw, 0, 0);
                        }
                        _poses[i] = pargb;
                    }
                }
            }
        }

        private static Bitmap CreateFallbackPose()
        {
            Bitmap bmp = new Bitmap(192, 192, PixelFormat.Format32bppPArgb);
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.Transparent);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                using (SolidBrush b = new SolidBrush(Color.FromArgb(240, 232, 220))) g.FillEllipse(b, 48, 56, 96, 96);
            }
            return bmp;
        }

        private static Cursor BuildCuteHandCursor(out IntPtr handle)
        {
            handle = IntPtr.Zero;
            try
            {
                using (Bitmap bmp = new Bitmap(32, 32, PixelFormat.Format32bppArgb))
                {
                    using (Graphics g = Graphics.FromImage(bmp))
                    {
                        g.Clear(Color.Transparent);
                        g.SmoothingMode = SmoothingMode.AntiAlias;
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        using (GraphicsPath sh = BuildHandPath(1.0f, 1.5f))
                        using (SolidBrush sb = new SolidBrush(Color.FromArgb(55, 60, 48, 40))) g.FillPath(sb, sh);
                        using (GraphicsPath hand = BuildHandPath(0f, 0f))
                        {
                            using (LinearGradientBrush fill = new LinearGradientBrush(new Rectangle(0, 0, 32, 32), Color.FromArgb(255, 255, 253, 249), Color.FromArgb(255, 246, 236, 226), LinearGradientMode.Vertical))
                                g.FillPath(fill, hand);
                            using (Pen outline = new Pen(Color.FromArgb(235, 118, 94, 78), 1.45f))
                            { outline.LineJoin = LineJoin.Round; outline.StartCap = LineCap.Round; outline.EndCap = LineCap.Round; g.DrawPath(outline, hand); }
                        }
                        using (Pen crease = new Pen(Color.FromArgb(145, 162, 134, 116), 1.0f))
                        { crease.StartCap = LineCap.Round; crease.EndCap = LineCap.Round; g.DrawLine(crease, 12.6f, 12.2f, 13.0f, 16.5f); g.DrawLine(crease, 17.0f, 11.4f, 16.9f, 16.0f); g.DrawLine(crease, 21.2f, 12.8f, 20.5f, 17.0f); }
                        using (SolidBrush pad = new SolidBrush(Color.FromArgb(95, 244, 178, 178))) g.FillEllipse(pad, 13.0f, 17.8f, 6.2f, 4.4f);
                    }
                    IntPtr hIcon = bmp.GetHicon();
                    NativeMethods.ICONINFO info;
                    if (NativeMethods.GetIconInfo(hIcon, out info))
                    {
                        info.fIcon = false; info.xHotspot = 15; info.yHotspot = 14;
                        IntPtr curHandle = NativeMethods.CreateIconIndirect(ref info);
                        if (info.hbmMask != IntPtr.Zero) NativeMethods.DeleteObject(info.hbmMask);
                        if (info.hbmColor != IntPtr.Zero) NativeMethods.DeleteObject(info.hbmColor);
                        NativeMethods.DestroyIcon(hIcon);
                        if (curHandle != IntPtr.Zero) { handle = curHandle; return new Cursor(curHandle); }
                    }
                    else NativeMethods.DestroyIcon(hIcon);
                }
            }
            catch { }
            return Cursors.Hand;
        }

        private static GraphicsPath BuildHandPath(float ox, float oy)
        {
            GraphicsPath p = new GraphicsPath();
            p.AddClosedCurve(new PointF[]
            {
                new PointF(11.0f + ox, 25.5f + oy), new PointF(9.0f + ox,  21.5f + oy),
                new PointF(5.5f + ox,  17.5f + oy), new PointF(6.2f + ox,  14.2f + oy),
                new PointF(8.8f + ox,  14.6f + oy), new PointF(10.0f + ox, 16.5f + oy),
                new PointF(9.3f + ox,  9.2f + oy),  new PointF(11.2f + ox, 7.0f + oy),
                new PointF(12.9f + ox, 9.0f + oy),  new PointF(13.2f + ox, 12.2f + oy),
                new PointF(13.4f + ox, 6.2f + oy),  new PointF(15.2f + ox, 4.4f + oy),
                new PointF(17.0f + ox, 6.2f + oy),  new PointF(17.0f + ox, 11.4f + oy),
                new PointF(17.8f + ox, 7.2f + oy),  new PointF(19.6f + ox, 5.8f + oy),
                new PointF(21.2f + ox, 7.6f + oy),  new PointF(21.1f + ox, 12.6f + oy),
                new PointF(22.2f + ox, 10.2f + oy), new PointF(24.0f + ox, 9.4f + oy),
                new PointF(25.2f + ox, 11.6f + oy), new PointF(24.4f + ox, 18.8f + oy),
                new PointF(22.6f + ox, 23.2f + oy), new PointF(20.6f + ox, 25.5f + oy)
            }, 0.32f);
            return p;
        }

        private void DisposePoseBitmaps()
        {
            for (int i = 0; i < _poses.Length; i++)
            {
                if (_poses[i] != null) { _poses[i].Dispose(); _poses[i] = null; }
            }
        }

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            DisposePoseBitmaps();
            foreach (KeyValuePair<CatBreed, Icon> kv in _breedIcons)
            {
                if (kv.Value != null && kv.Value != SystemIcons.Application) kv.Value.Dispose();
            }
            _breedIcons.Clear();
            if (_petCursor != null) { _petCursor.Dispose(); _petCursor = null; }
            if (_petCursorHandle != IntPtr.Zero) { NativeMethods.DestroyIcon(_petCursorHandle); _petCursorHandle = IntPtr.Zero; }
        }
    }
}
