// cullewie: the moving surfaces of the window, drawn on the CPU into bitmaps (WPF has no shaders of its own).
//  ShaderTile: the preview's tile shader (palette ramp + domain warp + swirl + grain; Done flips its cells to green)
//  Rim:        the liquid-metal edge of a card or button (two turning conic gradients) and its soft glow
// Colours are the preview's gold values moved to the accent (Recolor), as the preview does.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Cullewie
{
    public static class Fx
    {
        public static double Dist = .55, Swirl = .2, Gmix = .35, Gover = .18, Speed = .6;
        // accent: hue, saturation, lightness of the colour the gold becomes (buz mavisi #7CC8F0)
        public static double AccH = 200.7, AccS = .794, AccL = .714;
        const double BaseH = 48, BaseS = 1, BaseL = .48;
        public static double[][] Pal, Green, DarkP;
        static readonly List<IFx> Items = new List<IFx>();
        static readonly Stopwatch Clock = Stopwatch.StartNew();
        static double last, shT;
        static bool hooked;

        public interface IFx { bool Alive { get; } void Frame(double shT, double now, double dt); }

        public static void Init()
        {
            Pal = new[] { "#1b1407", "#5a4210", "#a27c20", "#d6bb6c" }.Select3(Recolor);
            Green = new[] { "#0a1a10", "#1c5232", "#3c9a62", "#a6dfba" }.Select3(Hex);
            DarkP = new[] { "#09090a", "#121214", "#1c1c1f", "#2b2924" }.Select3(Hex);
            if (!hooked) { hooked = true; CompositionTarget.Rendering += OnRender; }
        }
        public static void Add(IFx f) { Items.Add(f); }
        public static double Now { get { return Clock.Elapsed.TotalSeconds; } }

        static void OnRender(object s, EventArgs e)
        {
            double now = Clock.Elapsed.TotalSeconds, dt = Math.Min(.05, now - last);
            if (dt < 1.0 / 40) return;           // 40 frames a second are enough and keep the CPU quiet
            last = now; shT += dt * Speed * 2;
            for (int i = Items.Count - 1; i >= 0; i--)
            {
                if (!Items[i].Alive) { Items.RemoveAt(i); continue; }
                try { Items[i].Frame(shT, now, dt); } catch { }
            }
        }

        // ---------- colour ----------
        public static double[] Hex(string h)
        {
            h = h.TrimStart('#');
            return new[] { Convert.ToInt32(h.Substring(0, 2), 16) / 255.0, Convert.ToInt32(h.Substring(2, 2), 16) / 255.0, Convert.ToInt32(h.Substring(4, 2), 16) / 255.0 };
        }
        public static double[] ToHsl(double r, double g, double b)
        {
            double mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b)), l = (mx + mn) / 2, h = 0, s = 0;
            if (mx != mn)
            {
                double d = mx - mn; s = l > .5 ? d / (2 - mx - mn) : d / (mx + mn);
                h = mx == r ? (g - b) / d + (g < b ? 6 : 0) : mx == g ? (b - r) / d + 2 : (r - g) / d + 4; h *= 60;
            }
            return new[] { h, s, l };
        }
        static double Hue(double p, double q, double t) { t = (t % 1 + 1) % 1; return t < 1.0 / 6 ? p + (q - p) * 6 * t : t < .5 ? q : t < 2.0 / 3 ? p + (q - p) * (2.0 / 3 - t) * 6 : p; }
        public static double[] FromHsl(double h, double s, double l)
        {
            h = ((h % 360) + 360) % 360 / 360;
            if (s <= 0) return new[] { l, l, l };
            double q = l < .5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q;
            return new[] { Clamp(Hue(p, q, h + 1.0 / 3)), Clamp(Hue(p, q, h)), Clamp(Hue(p, q, h - 1.0 / 3)) };
        }
        public static double Clamp(double v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
        // the preview's mapGold: a gold colour moves to the accent; any other colour stays
        public static double[] Recolor(string hex)
        {
            var c = Hex(hex); var hsl = ToHsl(c[0], c[1], c[2]);
            if (hsl[0] < 38 || hsl[0] > 58 || hsl[1] < .35) return c;
            double nh = hsl[0] + (AccH - BaseH), ns = Math.Min(1, hsl[1] * AccS / BaseS);
            double nl = Clamp(hsl[2] + (AccL - BaseL) * (1 - Math.Abs(2 * hsl[2] - 1)));
            return FromHsl(nh, ns, nl);
        }
        public static Color ToColor(double[] c, double a = 1)
        {
            return Color.FromArgb((byte)(Clamp(a) * 255 + .5), (byte)(Clamp(c[0]) * 255 + .5), (byte)(Clamp(c[1]) * 255 + .5), (byte)(Clamp(c[2]) * 255 + .5));
        }
        static double[][] Select3(this string[] a, Func<string, double[]> f) { var r = new double[a.Length][]; for (int i = 0; i < a.Length; i++) r[i] = f(a[i]); return r; }

        // ---------- noise (the preview's GLSL, on doubles) ----------
        public static double H(double x, double y) { double v = Math.Sin(x * 127.1 + y * 311.7) * 43758.5453; return v - Math.Floor(v); }
        static double N(double x, double y)
        {
            double ix = Math.Floor(x), iy = Math.Floor(y), fx = x - ix, fy = y - iy;
            double ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy);
            double a = H(ix, iy), b = H(ix + 1, iy), c = H(ix, iy + 1), d = H(ix + 1, iy + 1);
            return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uy;
        }
        public static double Fbm(double x, double y)
        {
            double v = 0, a = .5;
            for (int i = 0; i < 4; i++) { v += a * N(x, y); x = x * 2.03 + 7.1; y = y * 2.03 + 7.1; a *= .5; }
            return v;
        }
        public static double Smooth(double e0, double e1, double x) { double t = Clamp((x - e0) / (e1 - e0)); return t * t * (3 - 2 * t); }
        public static void Ramp(double f, double[][] c, double[] o)
        {
            f = Clamp(f) * 3; int k = f < 1 ? 0 : f < 2 ? 1 : 2; double t = f - k;
            for (int i = 0; i < 3; i++) o[i] = c[k][i] + (c[k + 1][i] - c[k][i]) * t;
        }
    }

    // ---------- a shader tile ----------
    public class ShaderTile : Fx.IFx
    {
        public WriteableBitmap Bitmap;
        public FrameworkElement Host;              // drawn only while this is visible; dropped once it is unloaded
        public double Seed, Cell, Grain, Lift, Spd, Dn, DnTo;
        public bool Dark;
        readonly int W, H, LW, LH;                 // full size, and the smooth field's lower resolution
        readonly byte[] buf; readonly double[] field;
        bool wasLoaded;
        public ShaderTile(int w, int h, double seed, double cell, double grain, double lift, double spd, bool dark)
        {
            W = Math.Max(2, w); H = Math.Max(2, h); Seed = seed; Cell = cell; Grain = grain; Lift = lift; Spd = spd; Dark = dark;
            LW = Math.Max(2, W / 2 + 1); LH = Math.Max(2, H / 2 + 1);
            buf = new byte[W * H * 4]; field = new double[LW * LH];
            Bitmap = new WriteableBitmap(W, H, 96, 96, PixelFormats.Bgra32, null);
            Render(0);
        }
        public bool Dead;
        public bool Alive { get { if (Dead) return false; if (Host == null) return true; if (Host.IsLoaded) wasLoaded = true; return !(wasLoaded && !Host.IsLoaded); } }
        public void Frame(double shT, double now, double dt)
        {
            Dn += Math.Sign(DnTo - Dn) * Math.Min(Math.Abs(DnTo - Dn), dt / .7);
            if (Host != null && !Host.IsVisible) return;
            Render(shT * Spd);
        }
        public void Render(double T)
        {
            double t = T * .12 + Seed, S = Fx.Swirl, D = Fx.Dist;
            // the smooth part on a half-size grid
            for (int ly = 0; ly < LH; ly++)
                for (int lx = 0; lx < LW; lx++)
                {
                    double px = (lx * 2 + .5) / W - .5, py = .5 - (ly * 2 + .5) / H;
                    double r = Math.Sqrt(px * px + py * py), a = S * 5 * (1 - Fx.Smooth(0, .75, r)) + Math.Sin(t * .7) * S * .6;
                    double ca = Math.Cos(a), sa = Math.Sin(a), qx0 = ca * px - sa * py, qy0 = sa * px + ca * py;
                    double qx = Fx.Fbm(qx0 * 1.8 + t, qy0 * 1.8 - t * .6), qy = Fx.Fbm(qx0 * 1.8 + 3.7 - t * .5, qy0 * 1.8 + 1.9 + t * .4);
                    double wx = qx0 + D * 1.1 * (qx - .5), wy = qy0 + D * 1.1 * (qy - .5);
                    double f = .5 + .5 * Math.Sin(wx * 3.2 + wy * 2.1 + t * 1.3 + 2 * Fx.Fbm(wx * 1.3 - t * .3, wy * 1.3 - t * .3));
                    f = f + (Fx.Fbm(wx * 2.2 + t * .2, wy * 2.2 + t * .2) - f) * .35;
                    f = Fx.Smooth(.12, .88, f);
                    field[ly * LW + lx] = Lift + (1 - Lift) * f;
                }
            var A = Dark ? Fx.DarkP : Fx.Pal; var c = new double[3]; var g = new double[3];
            double gm = Fx.Gmix * Grain, go = Fx.Gover * Grain, thr = Dn * 1.08 - .04;
            int gx0 = (int)(Fx.H(t, 1) * 997), gy0 = (int)(Fx.H(2, t) * 991);
            for (int y = 0; y < H; y++)
            {
                double fy = y / 2.0; int y0 = Math.Min(LH - 2, (int)fy); double ty = fy - y0;
                for (int x = 0; x < W; x++)
                {
                    double fx = x / 2.0; int x0 = Math.Min(LW - 2, (int)fx); double tx = fx - x0;
                    double f0 = field[y0 * LW + x0] + (field[y0 * LW + x0 + 1] - field[y0 * LW + x0]) * tx;
                    double f1 = field[(y0 + 1) * LW + x0] + (field[(y0 + 1) * LW + x0 + 1] - field[(y0 + 1) * LW + x0]) * tx;
                    double f = f0 + (f1 - f0) * ty;
                    f += (Fx.H(x + gx0, y + gy0) - .5) * gm * .55;
                    Fx.Ramp(f, A, c);
                    if (thr > -.04)
                    {
                        double cx = Math.Floor((x + .5) / W * Cell), cy = Math.Floor((H - y - .5) / H * Cell);
                        if (Fx.H(cx + 3.1, cy + 3.1) < thr) { Fx.Ramp(f, Fx.Green, g); c[0] = g[0]; c[1] = g[1]; c[2] = g[2]; }
                    }
                    double n = (Fx.H(x * 1.37 + 11 + gx0, y * 1.37 + 11 + gy0) - .5) * go * .22;
                    int i = (y * W + x) * 4;
                    buf[i] = (byte)(Fx.Clamp(c[2] + n) * 255); buf[i + 1] = (byte)(Fx.Clamp(c[1] + n) * 255); buf[i + 2] = (byte)(Fx.Clamp(c[0] + n) * 255); buf[i + 3] = 255;
                }
            }
            Bitmap.WritePixels(new Int32Rect(0, 0, W, H), buf, W * 4, 0);
        }
    }

    // ---------- the liquid-metal rim ----------
    public class Rim : Fx.IFx
    {
        public WriteableBitmap Edge, Glow;
        public FrameworkElement Host;
        public double FlashStart = -10, OkRot;
        readonly int W, H, GW, GH; readonly double R, Thick;
        readonly double[][] stops; readonly double[] at; readonly bool highlights;
        readonly byte[] ebuf, gbuf; readonly double[] cover; readonly int[] ring;
        bool wasLoaded;
        // card: the bright rim with two white glints; button: the quieter muted rim
        public Rim(int w, int h, double radius, double thick, bool button)
        {
            W = Math.Max(4, w); H = Math.Max(4, h); R = radius; Thick = thick; highlights = !button;
            string[] hex = button ? new[] { "#b8901c", "#e6cc7a", "#7a5d10", "#c9a234", "#5e470c", "#d9bb5e", "#b8901c" }
                                  : new[] { "#F5C400", "#fff1b0", "#8a6a00", "#F5C400", "#2b2200", "#ffd84d", "#fffbe6", "#9c7a00", "#F5C400" };
            at = button ? new double[] { 0, 40, 110, 180, 250, 310, 360 } : new double[] { 0, 34, 80, 126, 172, 220, 244, 292, 360 };
            stops = new double[hex.Length][]; for (int i = 0; i < hex.Length; i++) stops[i] = Fx.Recolor(hex[i]);
            OkRot = 145 - Fx.AccH;
            Edge = new WriteableBitmap(W, H, 96, 96, PixelFormats.Bgra32, null); ebuf = new byte[W * H * 4];
            GW = Math.Max(4, W / 6); GH = Math.Max(4, H / 6);
            Glow = new WriteableBitmap(GW, GH, 96, 96, PixelFormats.Bgra32, null); gbuf = new byte[GW * GH * 4];
            // which pixels the edge covers, and how much (anti-aliased band of the rounded rectangle)
            var list = new List<int>(); cover = new double[W * H];
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++)
                {
                    double d = Sdf(x + .5, y + .5);       // < 0 inside
                    double a = Fx.Clamp(.5 - d) * Fx.Clamp(d + Thick + .5);
                    if (a > 0.003) { cover[y * W + x] = a; list.Add(y * W + x); }
                }
            ring = list.ToArray();
            Frame(0, 0, 0);
        }
        double Sdf(double x, double y)
        {
            double qx = Math.Abs(x - W / 2.0) - (W / 2.0 - R), qy = Math.Abs(y - H / 2.0) - (H / 2.0 - R);
            double ox = Math.Max(qx, 0), oy = Math.Max(qy, 0);
            return Math.Sqrt(ox * ox + oy * oy) + Math.Min(Math.Max(qx, qy), 0) - R;
        }
        public bool Dead;
        public bool Alive { get { if (Dead) return false; if (Host == null) return true; if (Host.IsLoaded) wasLoaded = true; return !(wasLoaded && !Host.IsLoaded); } }
        public void Flash(double now) { FlashStart = now; }
        // CSS conic: 0 deg at the top, clockwise
        static double Ang(double x, double y) { double a = Math.Atan2(x, -y) * 180 / Math.PI; return a < 0 ? a + 360 : a; }
        void Base(double ang, double[] o)
        {
            ang = ((ang % 360) + 360) % 360;
            int k = 0; while (k < at.Length - 2 && ang > at[k + 1]) k++;
            double t = (ang - at[k]) / (at[k + 1] - at[k]);
            for (int i = 0; i < 3; i++) o[i] = stops[k][i] + (stops[k + 1][i] - stops[k][i]) * t;
        }
        static double Glint(double ang)
        {
            ang = ((ang % 360) + 360) % 360;
            double a = 0;
            if (ang > 58 && ang < 76) a = .95 * (ang < 66 ? (ang - 58) / 8 : (76 - ang) / 10);
            if (ang > 222 && ang < 240) a = .8 * (ang < 230 ? (ang - 222) / 8 : (240 - ang) / 10);
            return a;
        }
        public void Frame(double shT, double now, double dt)
        {
            if (Host != null && !Host.IsVisible && dt > 0) return;
            double A = (now / 4.8 % 1) * 360;            // one turn in 4.8 s
            double ft = (now - FlashStart) / 1.95, env = ft < 0 || ft > 1 ? 0 : ft < .146 ? ft / .146 : ft < .83 ? 1 : (1 - ft) / .17;
            double cx = W / 2.0, cy = H / 2.0; var c = new double[3];
            foreach (int p in ring)
            {
                int x = p % W, y = p / W;
                double ang = Ang(x + .5 - cx, y + .5 - cy);
                Base(ang - A, c);
                if (highlights) { double gl = Glint(ang - (A * -1.7 + 40)); if (gl > 0) { var w = gl * (y > cy ? .84 : 1); c[0] += (1 - c[0]) * w; c[1] += (1 - c[1]) * w; c[2] += (1 - c[2]) * w; } }
                if (env > 0) Shift(c, env);
                int i = p * 4; double a = cover[p];
                ebuf[i] = (byte)(c[2] * 255 * a); ebuf[i + 1] = (byte)(c[1] * 255 * a); ebuf[i + 2] = (byte)(c[0] * 255 * a); ebuf[i + 3] = (byte)(255 * a);
            }
            Edge.WritePixels(new Int32Rect(0, 0, W, H), ebuf, W * 4, 0);
            for (int y = 0; y < GH; y++)
                for (int x = 0; x < GW; x++)
                {
                    double ang = Ang((x + .5) * W / GW - cx, (y + .5) * H / GH - cy);
                    Base(ang - A, c); if (env > 0) Shift(c, env);
                    int i = (y * GW + x) * 4;
                    gbuf[i] = (byte)(c[2] * 255); gbuf[i + 1] = (byte)(c[1] * 255); gbuf[i + 2] = (byte)(c[0] * 255); gbuf[i + 3] = 255;
                }
            Glow.WritePixels(new Int32Rect(0, 0, GW, GH), gbuf, GW * 4, 0);
        }
        // a finished step: the colours turn green for a moment (hue-rotate, a little more saturation and light)
        void Shift(double[] c, double env)
        {
            var hsl = Fx.ToHsl(c[0], c[1], c[2]);
            var o = Fx.FromHsl(hsl[0] + OkRot * env, Math.Min(1, hsl[1] * (1 + .25 * env)), hsl[2]);
            for (int i = 0; i < 3; i++) c[i] = Fx.Clamp(o[i] * (1 + .2 * env));
        }
    }

    // ---------- the background "Buz tozu": the preview's 2D canvas, as an element that draws itself every frame ----------
    // ~170 specks and a few shards at three depths drifting slowly up and sideways (near ones larger, brighter, faster),
    // each twinkling a little; a faint cold light from the top; film grain over everything, very low
    public class Dust : FrameworkElement, Fx.IFx
    {
        class P { public double x, y, s, a, vx, vy, tw, rot, vr; public int z; public bool shard; public Point[] pts; }
        readonly List<P> dust = new List<P>();
        readonly ImageBrush grain; readonly Random R = new Random();
        double now;
        public Dust()
        {
            IsHitTestVisible = false;
            for (int i = 0; i < 170; i++)
            {
                int z = R.NextDouble() < .62 ? 0 : R.NextDouble() < .7 ? 1 : 2;
                var p = new P { x = R.NextDouble(), y = R.NextDouble(), z = z, shard = z > 0 && R.NextDouble() < .28 };
                p.s = new[] { .5, 1.1, 1.9 }[z] * (.6 + R.NextDouble() * .8); p.a = new[] { .16, .28, .42 }[z] * (.6 + R.NextDouble() * .6);
                p.vx = (R.NextDouble() - .5) * .004 * (z + 1); p.vy = -(.002 + R.NextDouble() * .004) * (z + 1);
                p.tw = R.NextDouble() * 6.28; p.rot = R.NextDouble() * 6.28; p.vr = (R.NextDouble() - .5) * .6;
                int n = 3 + (R.NextDouble() < .5 ? 1 : 0); p.pts = new Point[n];
                for (int k = 0; k < n; k++) { double ang = k / 3.4 * 6.28 + R.NextDouble() * .8; p.pts[k] = new Point(Math.Cos(ang) * (.6 + R.NextDouble() * .6), Math.Sin(ang) * (.6 + R.NextDouble() * .6)); }
                dust.Add(p);
            }
            var g = new WriteableBitmap(128, 128, 96, 96, PixelFormats.Bgra32, null); var b = new byte[128 * 128 * 4];
            for (int i = 0; i < b.Length; i += 4) { byte v = (byte)R.Next(256); b[i] = b[i + 1] = b[i + 2] = v; b[i + 3] = 255; }
            g.WritePixels(new Int32Rect(0, 0, 128, 128), b, 512, 0);
            grain = new ImageBrush(g) { TileMode = TileMode.Tile, ViewportUnits = BrushMappingMode.Absolute, Viewport = new Rect(0, 0, 128, 128), Opacity = .01 };
            Fx.Add(this);
        }
        public bool Alive { get { return true; } }
        public void Frame(double shT, double t, double dt) { now = t; if (IsVisible) InvalidateVisual(); }
        protected override void OnRender(DrawingContext c)
        {
            double w = ActualWidth, h = ActualHeight; if (w <= 0) return;
            var lg = new RadialGradientBrush(Color.FromArgb(9, 124, 200, 240), Color.FromArgb(0, 124, 200, 240))
            { MappingMode = BrushMappingMode.Absolute, Center = new Point(w * .5, -h * .25), GradientOrigin = new Point(w * .5, -h * .25), RadiusX = h * 1.1, RadiusY = h * 1.1 };
            c.DrawRectangle(lg, null, new Rect(0, 0, w, h));
            double t = now;
            foreach (var p in dust)
            {
                double x = (((p.x + p.vx * t) % 1) + 1) % 1 * w, y = (((p.y + p.vy * t) % 1) + 1) % 1 * h;
                double al = p.a * (.75 + .25 * Math.Sin(t * 1.3 + p.tw));
                if (p.shard)
                {
                    double s = p.s * 2.4, r = p.rot + t * p.vr, cr = Math.Cos(r), sr = Math.Sin(r);
                    var geo = new StreamGeometry();
                    using (var ctx = geo.Open())
                    {
                        for (int k = 0; k < p.pts.Length; k++)
                        {
                            var q = new Point(x + (p.pts[k].X * cr - p.pts[k].Y * sr) * s, y + (p.pts[k].X * sr + p.pts[k].Y * cr) * s);
                            if (k == 0) ctx.BeginFigure(q, true, true); else ctx.LineTo(q, true, false);
                        }
                    }
                    c.DrawGeometry(new SolidColorBrush(Color.FromArgb((byte)(255 * Fx.Clamp(al * .55)), 200, 225, 238)),
                                   new Pen(new SolidColorBrush(Color.FromArgb((byte)(255 * Fx.Clamp(al)), 235, 246, 252)), .6), geo);
                }
                else c.DrawEllipse(new SolidColorBrush(Color.FromArgb((byte)(255 * Fx.Clamp(al)), 214, 232, 242)), null, new Point(x, y), p.s, p.s);
            }
            grain.Viewport = new Rect(-R.Next(128), -R.Next(128), 128, 128);
            c.DrawRectangle(grain, null, new Rect(0, 0, w, h));
        }
    }
}