param(
    [switch]$SkipCompile
)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$SrcDir = Join-Path $Root "src"
$AssetsDir = Join-Path $Root "assets"
$BuildResDir = Join-Path $Root "build\res"
$DistDir = Join-Path $Root "dist"
$OutExe = Join-Path $DistDir "WaterBuddy.exe"
$OldExe = Join-Path $DistDir "KittenBuddy.exe"
$Manifest = Join-Path $Root "app.manifest"
$Csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not $SkipCompile -and -not (Test-Path $Csc)) {
    throw "Missing C# compiler: $Csc"
}

if (Test-Path $OldExe) { Remove-Item $OldExe -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force -Path $BuildResDir | Out-Null
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

# Clean old staged resources so stale files aren't embedded
Get-ChildItem -Path $BuildResDir -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force

Add-Type -AssemblyName System.Drawing

$HelperCode = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class MultiBreedAssetProcessor
{
    private static bool IsNearWhiteBg(byte r, byte g, byte b, byte a)
    {
        if (a < 16) return true;
        int max = Math.Max(r, Math.Max(g, b));
        int min = Math.Min(r, Math.Min(g, b));
        return r >= 238 && g >= 238 && b >= 238 && (max - min) <= 16;
    }

    private static int Greenness(byte r, byte g, byte b)
    {
        return g - Math.Max(r, b);
    }

    private static bool DetectChromaGreen(int w, int h, int stride, byte[] pixels)
    {
        int greenCorners = 0;
        int[][] corners = new int[][] {
            new int[] { 2, 2 },
            new int[] { Math.Max(0, w - 7), 2 },
            new int[] { 2, Math.Max(0, h - 7) },
            new int[] { Math.Max(0, w - 7), Math.Max(0, h - 7) }
        };
        for (int c = 0; c < 4; c++)
        {
            int sr = 0, sg = 0, sb = 0, cnt = 0;
            for (int dy = 0; dy < 5; dy++)
            {
                int py = Math.Min(h - 1, corners[c][1] + dy);
                for (int dx = 0; dx < 5; dx++)
                {
                    int px = Math.Min(w - 1, corners[c][0] + dx);
                    int o = py * stride + px * 4;
                    sb += pixels[o];
                    sg += pixels[o + 1];
                    sr += pixels[o + 2];
                    cnt++;
                }
            }
            if (cnt > 0)
            {
                int ar = sr / cnt, ag = sg / cnt, ab = sb / cnt;
                if (ag - Math.Max(ar, ab) >= 45) greenCorners++;
            }
        }
        return greenCorners >= 3;
    }

    private static void KeyChromaGreen(int w, int h, int stride, byte[] pixels, out bool[] isBg)
    {
        // Estimate exact bg RGB from median of green border pixels
        List<int> rList = new List<int>();
        List<int> gList = new List<int>();
        List<int> bList = new List<int>();
        for (int x = 0; x < w; x += 4)
        {
            int o1 = x * 4;
            if (Greenness(pixels[o1 + 2], pixels[o1 + 1], pixels[o1]) >= 40)
            { rList.Add(pixels[o1 + 2]); gList.Add(pixels[o1 + 1]); bList.Add(pixels[o1]); }
            int o2 = (h - 1) * stride + x * 4;
            if (Greenness(pixels[o2 + 2], pixels[o2 + 1], pixels[o2]) >= 40)
            { rList.Add(pixels[o2 + 2]); gList.Add(pixels[o2 + 1]); bList.Add(pixels[o2]); }
        }
        for (int y = 0; y < h; y += 4)
        {
            int o1 = y * stride;
            if (Greenness(pixels[o1 + 2], pixels[o1 + 1], pixels[o1]) >= 40)
            { rList.Add(pixels[o1 + 2]); gList.Add(pixels[o1 + 1]); bList.Add(pixels[o1]); }
            int o2 = y * stride + (w - 1) * 4;
            if (Greenness(pixels[o2 + 2], pixels[o2 + 1], pixels[o2]) >= 40)
            { rList.Add(pixels[o2 + 2]); gList.Add(pixels[o2 + 1]); bList.Add(pixels[o2]); }
        }
        rList.Sort(); gList.Sort(); bList.Sort();
        float bgR = rList.Count > 0 ? rList[rList.Count / 2] : 77f;
        float bgG = gList.Count > 0 ? gList[gList.Count / 2] : 216f;
        float bgB = bList.Count > 0 ? bList[bList.Count / 2] : 98f;
        float bgGreen = Math.Max(45f, bgG - Math.Max(bgR, bgB));

        // Pass 1: Edge-seeded 4-connected BFS flood fill for clear chroma-green bg
        bool[] visited = new bool[w * h];
        isBg = new bool[w * h];
        Queue<int> queue = new Queue<int>();

        for (int x = 0; x < w; x++)
        {
            TryEnqueueGreen(x, 0, w, h, stride, pixels, visited, isBg, queue);
            TryEnqueueGreen(x, h - 1, w, h, stride, pixels, visited, isBg, queue);
        }
        for (int y = 0; y < h; y++)
        {
            TryEnqueueGreen(0, y, w, h, stride, pixels, visited, isBg, queue);
            TryEnqueueGreen(w - 1, y, w, h, stride, pixels, visited, isBg, queue);
        }
        while (queue.Count > 0)
        {
            int idx = queue.Dequeue();
            int px = idx % w, py = idx / w;
            if (px > 0) TryEnqueueGreen(px - 1, py, w, h, stride, pixels, visited, isBg, queue);
            if (px < w - 1) TryEnqueueGreen(px + 1, py, w, h, stride, pixels, visited, isBg, queue);
            if (py > 0) TryEnqueueGreen(px, py - 1, w, h, stride, pixels, visited, isBg, queue);
            if (py < h - 1) TryEnqueueGreen(px, py + 1, w, h, stride, pixels, visited, isBg, queue);
        }

        // Pass 1b: Remove enclosed chroma-green pockets (e.g. gaps between legs, tail, paws, keyboard).
        // Safe for ALL colors: white/cream fur, white keyboards, blue eyes, pink tongues, and light-blue bowls never hit G-max(R,B) >= 46!
        for (int y = 0; y < h; y++)
        {
            int row = y * stride;
            for (int x = 0; x < w; x++)
            {
                int id = y * w + x;
                if (isBg[id]) continue;
                int o = row + x * 4;
                int gn = Greenness(pixels[o + 2], pixels[o + 1], pixels[o]);
                if (gn >= 46 || pixels[o + 3] < 16)
                {
                    isBg[id] = true;
                }
            }
        }

        // Clear all background pixels (zero RGB too so bicubic downscale never bleeds green!)
        for (int y = 0; y < h; y++)
        {
            int row = y * stride;
            for (int x = 0; x < w; x++)
            {
                if (isBg[y * w + x])
                {
                    int o = row + x * 4;
                    pixels[o] = 0; pixels[o + 1] = 0; pixels[o + 2] = 0; pixels[o + 3] = 0;
                }
            }
        }

        // Pass 2: Build 3-ring inward distance map from transparent background
        byte[] ringDist = new byte[w * h];
        Queue<int> edgeQ = new Queue<int>();
        for (int y = 0; y < h; y++)
        {
            for (int x = 0; x < w; x++)
            {
                int id = y * w + x;
                if (isBg[id]) continue;
                bool touch = (x > 0 && isBg[id - 1]) || (x < w - 1 && isBg[id + 1]) ||
                             (y > 0 && isBg[id - w]) || (y < h - 1 && isBg[id + w]);
                if (touch) { ringDist[id] = 1; edgeQ.Enqueue(id); }
            }
        }
        while (edgeQ.Count > 0)
        {
            int id = edgeQ.Dequeue();
            byte d = ringDist[id];
            if (d >= 3) continue;
            int x = id % w, y = id / w;
            int[] nbs = new int[4] { x > 0 ? id - 1 : -1, x < w - 1 ? id + 1 : -1, y > 0 ? id - w : -1, y < h - 1 ? id + w : -1 };
            for (int i = 0; i < 4; i++)
            {
                int nb = nbs[i];
                if (nb >= 0 && !isBg[nb] && ringDist[nb] == 0)
                {
                    ringDist[nb] = (byte)(d + 1);
                    edgeQ.Enqueue(nb);
                }
            }
        }

        // Pass 3: Soft alpha matte + bg color unmixing + strong green spill suppression
        for (int y = 0; y < h; y++)
        {
            int row = y * stride;
            for (int x = 0; x < w; x++)
            {
                int id = y * w + x;
                if (isBg[id]) continue;
                int o = row + x * 4;
                byte b = pixels[o];
                byte g = pixels[o + 1];
                byte r = pixels[o + 2];
                byte a = pixels[o + 3];
                if (a == 0) continue;

                int gn = Greenness(r, g, b);
                byte d = ringDist[id];

                if (d == 1 || d == 2)
                {
                    if (gn > 4)
                    {
                        float upper = d == 1 ? 44f : 56f;
                        float lower = d == 1 ? 4f : 12f;
                        float t = (gn - lower) / Math.Max(1f, upper - lower);
                        if (t < 0f) t = 0f;
                        if (t > 1f) t = 1f;
                        float fgAlpha = 1f - t;
                        if (d == 1 && fgAlpha <= 0.08f)
                        {
                            isBg[id] = true;
                            pixels[o] = 0; pixels[o + 1] = 0; pixels[o + 2] = 0; pixels[o + 3] = 0;
                            continue;
                        }
                        // Unmix green screen tint from semi-transparent edge pixels
                        float inv = Math.Max(fgAlpha, 0.30f);
                        int nr = ClampByte((int)Math.Round((r - bgR * t) / inv));
                        int ng = ClampByte((int)Math.Round((g - bgG * t) / inv));
                        int nb2 = ClampByte((int)Math.Round((b - bgB * t) / inv));
                        r = (byte)nr; g = (byte)ng; b = (byte)nb2;
                        if (d == 1) a = (byte)ClampByte((int)Math.Round(a * fgAlpha));
                        else a = (byte)ClampByte((int)Math.Round(a * Math.Max(0.45f, 1f - t * 0.65f)));
                    }

                    // Strong despill on boundary pixels (zero green halo on snow-white Ragdoll fur!)
                    int maxRB = Math.Max(r, b);
                    if (g > maxRB)
                    {
                        if (Math.Abs(r - b) <= 24)
                        {
                            // Neutral white/cream/gray fur edge: pull G down cleanly to average of R & B
                            g = (byte)((r + b) / 2);
                        }
                        else
                        {
                            // Blue bowl or warm brown edge: clamp G safely to max(R, B)
                            g = (byte)maxRB;
                        }
                    }
                    pixels[o] = b; pixels[o + 1] = g; pixels[o + 2] = r; pixels[o + 3] = a;
                }
                else if (d == 3)
                {
                    int maxRB = Math.Max(r, b);
                    if (g > maxRB + 2)
                    {
                        g = (byte)(Math.Abs(r - b) <= 20 ? ((r + b) / 2) : maxRB);
                        pixels[o + 1] = g;
                    }
                }
                else
                {
                    // Global safety despill for subtle bounce light trapped inside fluffy white fur/whiskers
                    int maxRB = Math.Max(r, b);
                    if (g > maxRB + 6)
                    {
                        int target = Math.Abs(r - b) <= 20 ? ((r + b) / 2) : maxRB;
                        pixels[o + 1] = (byte)((g + target * 2) / 3);
                    }
                }
            }
        }
    }

    private static void KeyWhiteBg(int w, int h, int stride, byte[] pixels, string poseName, out bool[] isBg)
    {
        bool[] visited = new bool[w * h];
        isBg = new bool[w * h];
        Queue<int> queue = new Queue<int>();

        for (int x = 0; x < w; x++)
        {
            TryEnqueueWhite(x, 0, w, h, stride, pixels, visited, isBg, queue);
            TryEnqueueWhite(x, h - 1, w, h, stride, pixels, visited, isBg, queue);
        }
        for (int y = 0; y < h; y++)
        {
            TryEnqueueWhite(0, y, w, h, stride, pixels, visited, isBg, queue);
            TryEnqueueWhite(w - 1, y, w, h, stride, pixels, visited, isBg, queue);
        }
        while (queue.Count > 0)
        {
            int idx = queue.Dequeue();
            int px = idx % w, py = idx / w;
            if (px > 0) TryEnqueueWhite(px - 1, py, w, h, stride, pixels, visited, isBg, queue);
            if (px < w - 1) TryEnqueueWhite(px + 1, py, w, h, stride, pixels, visited, isBg, queue);
            if (py > 0) TryEnqueueWhite(px, py - 1, w, h, stride, pixels, visited, isBg, queue);
            if (py < h - 1) TryEnqueueWhite(px, py + 1, w, h, stride, pixels, visited, isBg, queue);
        }

        for (int y = 0; y < h; y++)
        {
            int row = y * stride;
            for (int x = 0; x < w; x++)
            {
                if (isBg[y * w + x])
                {
                    int o = row + x * 4;
                    pixels[o] = 0; pixels[o + 1] = 0; pixels[o + 2] = 0; pixels[o + 3] = 0;
                }
            }
        }

        bool isKeyboardPose = poseName == "typing_a" || poseName == "typing_b" ||
                              poseName == "pull_keyboard" || poseName == "typing_frustrated" ||
                              poseName == "typing_frantic" || poseName == "head_slam";

        // Pass 1b: Remove enclosed pure-white background pockets (strictly skip ALL 6 keyboard poses!)
        if (!isKeyboardPose)
        {
            bool[] pVis = new bool[w * h];
            List<int> comp = new List<int>();
            Queue<int> pq = new Queue<int>();
            for (int y = (int)(h * 0.42); y < h; y++)
            {
                int row = y * stride;
                for (int x = 0; x < w; x++)
                {
                    int id = y * w + x;
                    if (isBg[id] || pVis[id]) continue;
                    int o = row + x * 4;
                    byte b = pixels[o], g = pixels[o + 1], r = pixels[o + 2];
                    if (r >= 242 && g >= 242 && b >= 242 && (Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b))) <= 9)
                    {
                        comp.Clear(); pVis[id] = true; pq.Enqueue(id);
                        while (pq.Count > 0)
                        {
                            int cid = pq.Dequeue(); comp.Add(cid);
                            int cx = cid % w, cy = cid / w;
                            int[] nbs = new int[4] { cx > 0 ? cid - 1 : -1, cx < w - 1 ? cid + 1 : -1, cy > 0 ? cid - w : -1, cy < h - 1 ? cid + w : -1 };
                            for (int ni = 0; ni < 4; ni++)
                            {
                                int nb = nbs[ni];
                                if (nb < 0 || isBg[nb] || pVis[nb]) continue;
                                int no = (nb / w) * stride + (nb % w) * 4;
                                byte nbb = pixels[no], nbg = pixels[no + 1], nbr = pixels[no + 2];
                                if (nbr >= 240 && nbg >= 240 && nbb >= 240 && (Math.Max(nbr, Math.Max(nbg, nbb)) - Math.Min(nbr, Math.Min(nbg, nbb))) <= 10)
                                { pVis[nb] = true; pq.Enqueue(nb); }
                            }
                        }
                        if (comp.Count >= 180)
                        {
                            for (int ci = 0; ci < comp.Count; ci++)
                            {
                                int cid = comp[ci]; isBg[cid] = true;
                                int co = (cid / w) * stride + (cid % w) * 4;
                                pixels[co] = 0; pixels[co + 1] = 0; pixels[co + 2] = 0; pixels[co + 3] = 0;
                            }
                        }
                    }
                }
            }
        }

        // Floor-plane neutral cast-shadow peel (strictly skip keyboard poses & blue bowl highlights)
        if (!isKeyboardPose)
        {
            Queue<int> sq = new Queue<int>();
            int floorY = (int)(h * 0.66);
            for (int y = floorY; y < h; y++)
            {
                for (int x = 0; x < w; x++)
                {
                    int id = y * w + x;
                    if (isBg[id]) continue;
                    bool touch = (x > 0 && isBg[id - 1]) || (x < w - 1 && isBg[id + 1]) || (y > 0 && isBg[id - w]) || (y < h - 1 && isBg[id + w]);
                    if (!touch) continue;
                    int o = y * stride + x * 4;
                    byte b = pixels[o], g = pixels[o + 1], r = pixels[o + 2];
                    int chroma = Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b));
                    if ((r + g + b) / 3 >= 198 && chroma <= 10 && Math.Abs(r - b) <= 9 && (b - r) <= 4)
                    { isBg[id] = true; pixels[o] = 0; pixels[o + 1] = 0; pixels[o + 2] = 0; pixels[o + 3] = 0; sq.Enqueue(id); }
                }
            }
            while (sq.Count > 0)
            {
                int cid = sq.Dequeue(); int cx = cid % w, cy = cid / w;
                int[] nbs = new int[4] { cx > 0 ? cid - 1 : -1, cx < w - 1 ? cid + 1 : -1, cy > floorY ? cid - w : -1, cy < h - 1 ? cid + w : -1 };
                for (int ni = 0; ni < 4; ni++)
                {
                    int nb = nbs[ni]; if (nb < 0 || isBg[nb]) continue;
                    int no = (nb / w) * stride + (nb % w) * 4;
                    byte b = pixels[no], g = pixels[no + 1], r = pixels[no + 2];
                    int chroma = Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b));
                    if ((r + g + b) / 3 >= 198 && chroma <= 10 && Math.Abs(r - b) <= 9 && (b - r) <= 4)
                    { isBg[nb] = true; pixels[no] = 0; pixels[no + 1] = 0; pixels[no + 2] = 0; pixels[no + 3] = 0; sq.Enqueue(nb); }
                }
            }
        }

        for (int pass = 0; pass < 3; pass++)
        {
            List<int> toClear = new List<int>();
            for (int y = 0; y < h; y++)
            {
                int row = y * stride;
                bool onFloor = y >= (int)(h * 0.62) && !isKeyboardPose;
                for (int x = 0; x < w; x++)
                {
                    int id = y * w + x; if (isBg[id]) continue;
                    bool touch = (x > 0 && isBg[id - 1]) || (x < w - 1 && isBg[id + 1]) || (y > 0 && isBg[id - w]) || (y < h - 1 && isBg[id + w]);
                    if (!touch) continue;
                    int o = row + x * 4;
                    byte b = pixels[o], g = pixels[o + 1], r = pixels[o + 2];
                    int chroma = Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b));
                    int lum = (r + g + b) / 3;
                    if ((pass == 0 && lum >= 224 && chroma <= 18) || (pass == 1 && lum >= 232 && chroma <= 15) || (onFloor && lum >= 216 && chroma <= 10))
                        toClear.Add(id);
                }
            }
            for (int i = 0; i < toClear.Count; i++)
            {
                int id = toClear[i]; isBg[id] = true;
                int o = (id / w) * stride + (id % w) * 4;
                pixels[o] = 0; pixels[o + 1] = 0; pixels[o + 2] = 0; pixels[o + 3] = 0;
            }
        }

        // 2-ring soft alpha feather + white defringe
        byte[] ringDist = new byte[w * h];
        Queue<int> edgeQ = new Queue<int>();
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++)
            {
                int id = y * w + x; if (isBg[id]) continue;
                if ((x > 0 && isBg[id - 1]) || (x < w - 1 && isBg[id + 1]) || (y > 0 && isBg[id - w]) || (y < h - 1 && isBg[id + w]))
                { ringDist[id] = 1; edgeQ.Enqueue(id); }
            }
        while (edgeQ.Count > 0)
        {
            int id = edgeQ.Dequeue(); if (ringDist[id] >= 2) continue;
            int x = id % w, y = id / w;
            int[] nbs = new int[4] { x > 0 ? id - 1 : -1, x < w - 1 ? id + 1 : -1, y > 0 ? id - w : -1, y < h - 1 ? id + w : -1 };
            for (int i = 0; i < 4; i++) { int nb = nbs[i]; if (nb >= 0 && !isBg[nb] && ringDist[nb] == 0) ringDist[nb] = 2; }
        }
        for (int y = 0; y < h; y++)
        {
            int row = y * stride;
            for (int x = 0; x < w; x++)
            {
                byte d = ringDist[y * w + x]; if (d == 0) continue;
                int o = row + x * 4;
                byte b = pixels[o], g = pixels[o + 1], r = pixels[o + 2], a = pixels[o + 3];
                if (a == 0) continue;
                int chroma = Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b));
                int lum = (r + g + b) / 3;
                if (d == 1)
                {
                    if (lum >= 165 && chroma <= 32)
                    {
                        float factor = Math.Max(0f, Math.Min(1f, (240f - lum) / 76f));
                        float newAlpha = (a / 255f) * factor;
                        if (newAlpha <= 0.04f) { pixels[o] = 0; pixels[o + 1] = 0; pixels[o + 2] = 0; pixels[o + 3] = 0; }
                        else
                        {
                            float inv = Math.Max(factor, 0.35f);
                            pixels[o] = (byte)ClampByte((int)Math.Round((b - 255f * (1f - factor)) / inv));
                            pixels[o + 1] = (byte)ClampByte((int)Math.Round((g - 255f * (1f - factor)) / inv));
                            pixels[o + 2] = (byte)ClampByte((int)Math.Round((r - 255f * (1f - factor)) / inv));
                            pixels[o + 3] = (byte)ClampByte((int)Math.Round(newAlpha * 255f));
                        }
                    }
                    else if (lum >= 200) pixels[o + 3] = (byte)ClampByte((int)Math.Round(a * Math.Max(0.45f, Math.Min(1f, (252f - lum) / 52f))));
                }
                else if (d == 2 && lum >= 210 && chroma <= 22)
                {
                    float factor = Math.Max(0.55f, Math.Min(1f, (246f - lum) / 36f));
                    float inv = Math.Max(factor, 0.6f);
                    pixels[o] = (byte)ClampByte((int)Math.Round((b - 255f * (1f - factor)) / inv));
                    pixels[o + 1] = (byte)ClampByte((int)Math.Round((g - 255f * (1f - factor)) / inv));
                    pixels[o + 2] = (byte)ClampByte((int)Math.Round((r - 255f * (1f - factor)) / inv));
                    pixels[o + 3] = (byte)ClampByte((int)Math.Round(a * factor));
                }
            }
        }
    }

    public static void ProcessPose(
        string inputPath,
        string outputPath,
        string poseName,
        int canvasSize,
        int baselineY,
        int fitMode,
        int targetW,
        int targetH,
        int xOffsetPx)
    {
        using (Bitmap srcOrig = new Bitmap(inputPath))
        {
            int workMax = 520;
            Bitmap work;
            if (srcOrig.Width > workMax || srcOrig.Height > workMax)
            {
                float ratio = Math.Min((float)workMax / srcOrig.Width, (float)workMax / srcOrig.Height);
                int nw = Math.Max(1, (int)Math.Round(srcOrig.Width * ratio));
                int nh = Math.Max(1, (int)Math.Round(srcOrig.Height * ratio));
                work = new Bitmap(nw, nh, PixelFormat.Format32bppArgb);
                using (Graphics g = Graphics.FromImage(work))
                {
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.SmoothingMode = SmoothingMode.HighQuality;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    using (ImageAttributes ia = new ImageAttributes())
                    {
                        ia.SetWrapMode(WrapMode.TileFlipXY);
                        g.DrawImage(srcOrig, new Rectangle(0, 0, nw, nh), 0, 0, srcOrig.Width, srcOrig.Height, GraphicsUnit.Pixel, ia);
                    }
                }
            }
            else
            {
                work = new Bitmap(srcOrig.Width, srcOrig.Height, PixelFormat.Format32bppArgb);
                using (Graphics g = Graphics.FromImage(work)) g.DrawImage(srcOrig, 0, 0, srcOrig.Width, srcOrig.Height);
            }

            using (work)
            {
                int w = work.Width, h = work.Height;
                Rectangle rect = new Rectangle(0, 0, w, h);
                BitmapData data = work.LockBits(rect, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
                int stride = data.Stride;
                byte[] pixels = new byte[Math.Abs(stride) * h];
                Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);

                bool isGreen = DetectChromaGreen(w, h, stride, pixels);
                bool[] isBg;
                if (isGreen) KeyChromaGreen(w, h, stride, pixels, out isBg);
                else KeyWhiteBg(w, h, stride, pixels, poseName, out isBg);

                for (int i = 0; i < pixels.Length; i += 4)
                    if (pixels[i + 3] == 0) { pixels[i] = 0; pixels[i + 1] = 0; pixels[i + 2] = 0; }

                int minX = w, minY = h, maxX = -1, maxY = -1;
                for (int y = 0; y < h; y++)
                {
                    int row = y * stride;
                    for (int x = 0; x < w; x++)
                        if (pixels[row + x * 4 + 3] > 20)
                        {
                            if (x < minX) minX = x; if (y < minY) minY = y;
                            if (x > maxX) maxX = x; if (y > maxY) maxY = y;
                        }
                }

                Marshal.Copy(pixels, 0, data.Scan0, pixels.Length);
                work.UnlockBits(data);

                Rectangle crop = (maxX >= minX && maxY >= minY)
                    ? new Rectangle(Math.Max(0, minX - 2), Math.Max(0, minY - 2), Math.Min(w, maxX + 3) - Math.Max(0, minX - 2), Math.Min(h, maxY + 3) - Math.Max(0, minY - 2))
                    : new Rectangle(0, 0, w, h);

                float scale = (fitMode == 1)
                    ? Math.Min((float)targetW / crop.Width, (float)targetH / crop.Height)
                    : Math.Min((float)targetH / crop.Height, (float)targetW / crop.Width);

                int drawW = Math.Max(1, (int)Math.Round(crop.Width * scale));
                int drawH = Math.Max(1, (int)Math.Round(crop.Height * scale));
                int dx = (canvasSize - drawW) / 2 + xOffsetPx;
                int dy = (fitMode == 2) ? ((canvasSize - drawH) / 2) : (baselineY - drawH);
                if (dx < 1) dx = 1;
                if (dx + drawW > canvasSize - 1) dx = canvasSize - 1 - drawW;
                if (dy < 1) dy = 1;

                using (Bitmap finalBmp = new Bitmap(canvasSize, canvasSize, PixelFormat.Format32bppArgb))
                {
                    using (Graphics g = Graphics.FromImage(finalBmp))
                    {
                        g.Clear(Color.Transparent);
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.SmoothingMode = SmoothingMode.HighQuality;
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        g.CompositingQuality = CompositingQuality.HighQuality;
                        using (ImageAttributes ia = new ImageAttributes())
                        {
                            ia.SetWrapMode(WrapMode.TileFlipXY);
                            g.DrawImage(work, new Rectangle(dx, dy, drawW, drawH), crop.X, crop.Y, crop.Width, crop.Height, GraphicsUnit.Pixel, ia);
                        }
                    }

                    BitmapData fd = finalBmp.LockBits(new Rectangle(0, 0, canvasSize, canvasSize), ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
                    byte[] fp = new byte[Math.Abs(fd.Stride) * canvasSize];
                    Marshal.Copy(fd.Scan0, fp, 0, fp.Length);
                    for (int i = 0; i < fp.Length; i += 4)
                    {
                        if (fp[i + 3] <= 3) { fp[i] = 0; fp[i + 1] = 0; fp[i + 2] = 0; fp[i + 3] = 0; }
                        else if (isGreen && fp[i + 1] > Math.Max(fp[i + 2], fp[i]) + 2)
                        {
                            // Tiny post-bicubic safety clamp against any green fringe on white fur
                            int nr = fp[i + 2], nb = fp[i];
                            fp[i + 1] = (byte)(Math.Abs(nr - nb) <= 22 ? ((nr + nb) / 2) : Math.Max(nr, nb));
                        }
                    }
                    Marshal.Copy(fp, 0, fd.Scan0, fp.Length);
                    finalBmp.UnlockBits(fd);

                    finalBmp.Save(outputPath, ImageFormat.Png);
                }
            }
        }
    }

    private static int ClampByte(int v) { return v < 0 ? 0 : (v > 255 ? 255 : v); }

    private static void TryEnqueueWhite(int x, int y, int w, int h, int stride, byte[] pixels, bool[] visited, bool[] isBg, Queue<int> queue)
    {
        int id = y * w + x; if (visited[id]) return; visited[id] = true;
        int o = y * stride + x * 4;
        if (IsNearWhiteBg(pixels[o + 2], pixels[o + 1], pixels[o], pixels[o + 3])) { isBg[id] = true; queue.Enqueue(id); }
    }

    private static void TryEnqueueGreen(int x, int y, int w, int h, int stride, byte[] pixels, bool[] visited, bool[] isBg, Queue<int> queue)
    {
        int id = y * w + x; if (visited[id]) return; visited[id] = true;
        int o = y * stride + x * 4;
        if (pixels[o + 3] < 16 || Greenness(pixels[o + 2], pixels[o + 1], pixels[o]) >= 42) { isBg[id] = true; queue.Enqueue(id); }
    }

    private static byte[] EncodeBmpDib32(Bitmap bmp)
    {
        int sz = bmp.Width;
        BitmapData bd = bmp.LockBits(new Rectangle(0, 0, sz, sz), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int srcStride = bd.Stride;
        byte[] srcPx = new byte[Math.Abs(srcStride) * sz];
        Marshal.Copy(bd.Scan0, srcPx, 0, srcPx.Length);
        bmp.UnlockBits(bd);

        int andStride = ((sz + 31) / 32) * 4;
        using (MemoryStream ms = new MemoryStream())
        using (BinaryWriter bw = new BinaryWriter(ms))
        {
            bw.Write((uint)40); bw.Write((int)sz); bw.Write((int)(sz * 2));
            bw.Write((ushort)1); bw.Write((ushort)32); bw.Write((uint)0);
            bw.Write((uint)(sz * sz * 4 + andStride * sz));
            bw.Write((int)0); bw.Write((int)0); bw.Write((uint)0); bw.Write((uint)0);
            for (int y = sz - 1; y >= 0; y--) bw.Write(srcPx, y * srcStride, sz * 4);
            for (int y = sz - 1; y >= 0; y--)
            {
                byte[] maskRow = new byte[andStride];
                int row = y * srcStride;
                for (int x = 0; x < sz; x++)
                    if (srcPx[row + x * 4 + 3] == 0) maskRow[x / 8] |= (byte)(0x80 >> (x % 8));
                bw.Write(maskRow);
            }
            return ms.ToArray();
        }
    }

    private static GraphicsPath CreateSquircle(RectangleF r, float radius)
    {
        GraphicsPath p = new GraphicsPath();
        float d = Math.Min(radius * 2f, Math.Min(r.Width, r.Height));
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    public static void BuildBreedIcon(string rawIdlePath, string icoPath, float headShiftX)
    {
        string tmpCutout = icoPath + ".hi.png";
        ProcessPose(rawIdlePath, tmpCutout, "idle", 512, 492, 0, 476, 444, 0);

        int[] sizes = new int[] { 16, 24, 32, 48, 64, 128, 256 };
        List<byte[]> frames = new List<byte[]>();

        using (Bitmap src = new Bitmap(tmpCutout))
        {
            BitmapData bd = src.LockBits(new Rectangle(0, 0, src.Width, src.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            byte[] px = new byte[Math.Abs(bd.Stride) * src.Height];
            Marshal.Copy(bd.Scan0, px, 0, px.Length);
            int stride = bd.Stride;
            int minX = src.Width, minY = src.Height, maxX = -1, maxY = -1;
            for (int y = 0; y < src.Height; y++)
                for (int x = 0; x < src.Width; x++)
                    if (px[y * stride + x * 4 + 3] > 32)
                    {
                        if (x < minX) minX = x; if (y < minY) minY = y;
                        if (x > maxX) maxX = x; if (y > maxY) maxY = y;
                    }
            src.UnlockBits(bd);

            int catH = Math.Max(1, maxY - minY + 1);
            int catW = Math.Max(1, maxX - minX + 1);
            int cropSize = (int)Math.Round(Math.Max(catH * 0.62, catW * 0.80));
            int headCenterX = (minX + maxX) / 2 + (int)Math.Round(catW * headShiftX);
            int cropX = Math.Max(0, Math.Min(src.Width - cropSize, headCenterX - cropSize / 2));
            int cropY = Math.Max(0, Math.Min(src.Height - cropSize, minY - (int)Math.Round(catH * 0.03)));
            Rectangle headCrop = new Rectangle(cropX, cropY, Math.Min(cropSize, src.Width - cropX), Math.Min(cropSize, src.Height - cropY));

            foreach (int sz in sizes)
            {
                using (Bitmap frame = new Bitmap(sz, sz, PixelFormat.Format32bppArgb))
                {
                    using (Graphics g = Graphics.FromImage(frame))
                    {
                        g.Clear(Color.Transparent);
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.SmoothingMode = SmoothingMode.AntiAlias;
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        g.CompositingQuality = CompositingQuality.HighQuality;

                        float pad = sz <= 24 ? 0.5f : sz * 0.035f;
                        float side = sz - pad * 2f;
                        RectangleF badgeRect = new RectangleF(pad, pad, side, side);
                        using (GraphicsPath sq = CreateSquircle(badgeRect, side * 0.28f))
                        {
                            using (LinearGradientBrush bg = new LinearGradientBrush(badgeRect, Color.FromArgb(255, 255, 251, 245), Color.FromArgb(255, 242, 230, 215), LinearGradientMode.Vertical))
                                g.FillPath(bg, sq);
                            g.SetClip(sq);
                            float imgPad = sz * 0.02f;
                            g.DrawImage(src, new RectangleF(pad + imgPad, pad + imgPad * 1.4f, side - imgPad * 2f, side - imgPad * 0.6f), headCrop, GraphicsUnit.Pixel);
                            g.ResetClip();
                            using (Pen rim = new Pen(Color.FromArgb(190, 196, 168, 144), Math.Max(1.0f, sz / 32.0f * 1.15f)))
                                g.DrawPath(rim, sq);
                        }
                    }
                    if (sz <= 48) frames.Add(EncodeBmpDib32(frame));
                    else using (MemoryStream ms = new MemoryStream()) { frame.Save(ms, ImageFormat.Png); frames.Add(ms.ToArray()); }
                }
            }
        }
        try { File.Delete(tmpCutout); } catch { }

        using (FileStream fs = new FileStream(icoPath, FileMode.Create, FileAccess.Write))
        using (BinaryWriter bw = new BinaryWriter(fs))
        {
            bw.Write((ushort)0); bw.Write((ushort)1); bw.Write((ushort)sizes.Length);
            int offset = 6 + 16 * sizes.Length;
            for (int i = 0; i < sizes.Length; i++)
            {
                int sz = sizes[i];
                bw.Write((byte)(sz >= 256 ? 0 : sz)); bw.Write((byte)(sz >= 256 ? 0 : sz));
                bw.Write((byte)0); bw.Write((byte)0);
                bw.Write((ushort)1); bw.Write((ushort)32);
                bw.Write((uint)frames[i].Length); bw.Write((uint)offset);
                offset += frames[i].Length;
            }
            for (int i = 0; i < frames.Count; i++) bw.Write(frames[i]);
        }
    }

    public static void BuildBreedCheckSheet(string breedDir, string breedLabel, string outPath)
    {
        string[] posesA = new string[] {
            "idle", "thirsty", "typing_a", "typing_b", "pet_happy", "sleep",
            "drink_lap", "drink_done", "dehydrated", "sedentary_fidget", "stretch", "roll",
            "yawn", "pull_keyboard", "typing_frustrated", "typing_frantic", "head_slam", "dangling", "poke_belly"
        };
        string[] posesB = new string[] {
            "idle", "thirsty", "typing_a", "typing_b", "pet_happy", "sleep",
            "drink_lap", "drink_done", "dehydrated", "sedentary_fidget", "stretch", "roll",
            "yawn", "pull_keyboard", "typing_frustrated", "typing_frantic", "head_slam"
        };
        int cellW = 148, cellH = 166, cols = 10;
        bool hasB = Directory.Exists(Path.Combine(breedDir, "style_b")) && File.Exists(Path.Combine(Path.Combine(breedDir, "style_b"), "idle.png"));
        int rows = hasB ? 8 : 4;
        using (Bitmap sheet = new Bitmap(cols * cellW, rows * cellH, PixelFormat.Format32bppArgb))
        using (Graphics g = Graphics.FromImage(sheet))
        using (Font font = new Font("Consolas", 7.2f))
        using (Pen basePen = new Pen(Color.FromArgb(95, 255, 110, 110), 1f))
        {
            basePen.DashStyle = DashStyle.Dot;
            Color darkBg = Color.FromArgb(24, 28, 36);
            Color lightBg = Color.FromArgb(245, 241, 235);
            int stCount = hasB ? 2 : 1;
            for (int stIdx = 0; stIdx < stCount; stIdx++)
            {
                string st = stIdx == 0 ? "style_a" : "style_b";
                string[] list = stIdx == 0 ? posesA : posesB;
                for (int mode = 0; mode < 2; mode++)
                {
                    Color bg = mode == 0 ? darkBg : lightBg;
                    Brush tb = mode == 0 ? Brushes.LightGray : Brushes.DimGray;
                    int baseRow = stIdx * 4 + mode * 2;
                    for (int i = 0; i < list.Length; i++)
                    {
                        int col = i % cols, row = baseRow + (i / cols);
                        int x = col * cellW, y = row * cellH;
                        using (SolidBrush b = new SolidBrush(bg)) g.FillRectangle(b, x + 1, y + 1, cellW - 2, cellH - 2);
                        string p = Path.Combine(Path.Combine(breedDir, st), list[i] + ".png");
                        if (File.Exists(p))
                        {
                            using (Bitmap img = new Bitmap(p)) g.DrawImage(img, x + 2, y + 2, 144, 144);
                        }
                        if (list[i] != "dangling") g.DrawLine(basePen, x + 6, y + 2 + 139, x + cellW - 6, y + 2 + 139);
                        g.DrawString((mode == 0 ? "D " : "L ") + (stIdx == 0 ? "A/" : "B/") + list[i], font, tb, x + 3, y + 148);
                    }
                }
            }
            sheet.Save(outPath, ImageFormat.Png);
        }
    }
}
"@

Add-Type -TypeDefinition $HelperCode -ReferencedAssemblies "System.Drawing"

$CanvasSize = 192
$BaselineY = 185

$CommonSpecs = @(
    @{ Name = "idle";              Fit = 0; W = 176; H = 158; XOff = 0 },
    @{ Name = "thirsty";           Fit = 0; W = 178; H = 156; XOff = 0 },
    @{ Name = "typing_a";          Fit = 0; W = 180; H = 154; XOff = 0 },
    @{ Name = "typing_b";          Fit = 0; W = 180; H = 154; XOff = 0 },
    @{ Name = "pet_happy";         Fit = 0; W = 174; H = 156; XOff = 0 },
    @{ Name = "sleep";             Fit = 1; W = 158; H = 128; XOff = 0 },
    @{ Name = "drink_lap";         Fit = 1; W = 176; H = 148; XOff = 0 },
    @{ Name = "drink_done";        Fit = 0; W = 178; H = 156; XOff = 0 },
    @{ Name = "dehydrated";        Fit = 1; W = 180; H = 128; XOff = 0 },
    @{ Name = "sedentary_fidget";  Fit = 0; W = 174; H = 158; XOff = 0 },
    @{ Name = "stretch";           Fit = 0; W = 178; H = 154; XOff = 0 },
    @{ Name = "roll";              Fit = 1; W = 166; H = 146; XOff = 0 },
    @{ Name = "yawn";              Fit = 0; W = 176; H = 156; XOff = 0 },
    @{ Name = "pull_keyboard";     Fit = 0; W = 178; H = 154; XOff = 0 },
    @{ Name = "typing_frustrated"; Fit = 0; W = 178; H = 156; XOff = 0 },
    @{ Name = "typing_frantic";    Fit = 0; W = 180; H = 154; XOff = 0 },
    @{ Name = "head_slam";         Fit = 1; W = 180; H = 132; XOff = 0 }
)

$StyleAOnlySpecs = @(
    @{ Name = "dangling";          Fit = 2; W = 170; H = 168; XOff = 0 },
    @{ Name = "poke_belly";        Fit = 1; W = 166; H = 154; XOff = 0 }
)

$Breeds = @(
    @{ Id = "siamese"; HeadShift = 0.085 },
    @{ Id = "british"; HeadShift = 0.045 },
    @{ Id = "ragdoll"; HeadShift = 0.06 }
)

$ResourceArgs = @()
$IncludedBreeds = @()
$TotalResBytes = 0
$TotalCount = 0
$PrimaryIcon = $null

foreach ($b in $Breeds) {
    $bid = $b.Id
    $bRoot = Join-Path $AssetsDir $bid
    $dirA = Join-Path $bRoot "style_a"
    $dirB = Join-Path $bRoot "style_b"

    $hasA = Test-Path $dirA
    if ($hasA) {
        foreach ($sp in ($CommonSpecs + $StyleAOnlySpecs)) {
            if (-not (Test-Path (Join-Path $dirA "$($sp.Name).png"))) { $hasA = $false; break }
        }
    }
    $hasB = Test-Path $dirB
    if ($hasB) {
        foreach ($sp in $CommonSpecs) {
            if (-not (Test-Path (Join-Path $dirB "$($sp.Name).png"))) { $hasB = $false; break }
        }
    }

    if (-not $hasA -and -not $hasB) {
        Write-Host "SKIP breed '$bid' (no complete style folder yet)"
        continue
    }

    $styleSummary = @()
    if ($hasA) { $styleSummary += "style_a(19)" }
    if ($hasB) { $styleSummary += "style_b(17)" }
    Write-Host ("=== Processing breed: {0} [{1}] ===" -f $bid, ($styleSummary -join " + "))
    $IncludedBreeds += $bid
    $outBreedDir = Join-Path $BuildResDir $bid

    $breedBytes = 0
    $breedPoses = 0
    foreach ($st in @("style_a", "style_b")) {
        if ($st -eq "style_a" -and -not $hasA) {
            Write-Host "  SKIP $bid/style_a (incomplete)"
            continue
        }
        if ($st -eq "style_b" -and -not $hasB) {
            Write-Host "  SKIP $bid/style_b (incomplete; will auto-include once complete)"
            continue
        }
        New-Item -ItemType Directory -Force -Path (Join-Path $outBreedDir $st) | Out-Null
        $specs = if ($st -eq "style_a") { $CommonSpecs + $StyleAOnlySpecs } else { $CommonSpecs }
        foreach ($spec in $specs) {
            $name = $spec.Name
            $inFile = Join-Path (Join-Path $bRoot $st) "$name.png"
            $outFile = Join-Path (Join-Path $outBreedDir $st) "$name.png"
            [MultiBreedAssetProcessor]::ProcessPose($inFile, $outFile, $name, $CanvasSize, $BaselineY, $spec.Fit, $spec.W, $spec.H, $spec.XOff)
            $len = (Get-Item $outFile).Length
            $breedBytes += $len
            $TotalResBytes += $len
            $breedPoses++
            $TotalCount++
            $ResourceArgs += "/resource:$outFile,WaterBuddy.res.$bid.$st.$name.png"
        }
    }
    Write-Host ("  Processed {0} poses for {1}: {2:N1} KB ({3:N3} MB)" -f $breedPoses, $bid, ($breedBytes / 1024), ($breedBytes / 1048576))

    # Build per-breed 7-size app icon directly from raw high-res style_a\idle.png (or style_b\idle.png fallback)
    $icoOut = Join-Path $BuildResDir "icon_$bid.ico"
    $rawIdle = if ($hasA) { Join-Path $dirA "idle.png" } else { Join-Path $dirB "idle.png" }
    [MultiBreedAssetProcessor]::BuildBreedIcon($rawIdle, $icoOut, [float]$b.HeadShift)
    $icoKb = [Math]::Round((Get-Item $icoOut).Length / 1024, 1)
    Write-Host "  Generated 7-size icon_$bid.ico ($icoKb KB)"
    $ResourceArgs += "/resource:$icoOut,WaterBuddy.res.icon.$bid.ico"
    if ($bid -eq "siamese" -or $null -eq $PrimaryIcon) { $PrimaryIcon = $icoOut }

    # Generate cutout verification sheet for this breed
    $chkOut = Join-Path $BuildResDir "cutout_${bid}_check.png"
    [MultiBreedAssetProcessor]::BuildBreedCheckSheet($outBreedDir, $bid, $chkOut)
    Write-Host "  Generated $chkOut"
}

if ($IncludedBreeds.Count -eq 0) {
    throw "No complete breed folders found under $AssetsDir!"
}

Write-Host ("Included breeds ({0}): {1}" -f $IncludedBreeds.Count, ($IncludedBreeds -join ", "))
Write-Host ("Total {0} processed PNGs: {1:N1} KB ({2:N3} MB)" -f $TotalCount, ($TotalResBytes / 1024), ($TotalResBytes / 1048576))

if ($SkipCompile) {
    Write-Host "SkipCompile specified; stopping after asset processing."
    exit 0
}

$SourceFiles = Get-ChildItem -Path $SrcDir -Filter "*.cs" | Sort-Object Name | ForEach-Object { $_.FullName }
$CscArgs = @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/platform:anycpu",
    "/codepage:65001",
    "/utf8output",
    "/win32manifest:$Manifest",
    "/win32icon:$PrimaryIcon",
    "/out:$OutExe",
    "/r:System.dll",
    "/r:System.Core.dll",
    "/r:System.Drawing.dll",
    "/r:System.Windows.Forms.dll",
    "/r:System.Runtime.Serialization.dll"
)
$CscArgs += $ResourceArgs
$CscArgs += $SourceFiles

Write-Host "Compiling $($SourceFiles.Count) source files with csc.exe..."
& $Csc @CscArgs
if ($LASTEXITCODE -ne 0) { throw "csc.exe failed with exit code $LASTEXITCODE" }

$ExeItem = Get-Item $OutExe
$ExeKb = [Math]::Round($ExeItem.Length / 1024, 1)
$ExeMb = [Math]::Round($ExeItem.Length / 1048576, 3)
Write-Host "Build succeeded: $OutExe ($ExeKb KB / $ExeMb MB)"
if ($ExeItem.Length -gt 4194304) {
    Write-Warning "Output exe exceeds 4.0 MB target!"
}
