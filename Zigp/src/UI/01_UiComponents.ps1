# ==============================================================================
# UI 01: TACTICAL DARK GDI+ COMPONENT KIT & VISUAL TREE CANVAS
# ==============================================================================
$script:ZigpUiModuleDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:ZigpSrcRootDir  = Split-Path -Parent $script:ZigpUiModuleDir
if (-not ("RoKMinimalUi.RoKSelectBox" -as [type])) {
    $minUiCs = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace RoKMinimalUi
{
    public static class Theme
    {
        public static readonly Color Canvas      = Color.FromArgb(19, 22, 31);
        public static readonly Color Surface     = Color.FromArgb(26, 30, 42);
        public static readonly Color SurfaceHov  = Color.FromArgb(32, 37, 52);
        public static readonly Color Border      = Color.FromArgb(43, 50, 68);
        public static readonly Color Divider     = Color.FromArgb(36, 42, 56);
        public static readonly Color TextPrimary = Color.FromArgb(241, 245, 249);
        public static readonly Color TextMuted   = Color.FromArgb(142, 154, 174);
        public static readonly Color Accent      = Color.FromArgb(59, 130, 246);
        public static readonly Color AccentSoft  = Color.FromArgb(32, 52, 88);

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        public static void EnableDarkTitleBar(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return;
            try
            {
                int dark = 1;
                if (DwmSetWindowAttribute(hwnd, 20, ref dark, sizeof(int)) != 0)
                {
                    DwmSetWindowAttribute(hwnd, 19, ref dark, sizeof(int));
                }
            }
            catch { }
        }

        public static GraphicsPath RoundRect(Rectangle r, int radius)
        {
            GraphicsPath gp = new GraphicsPath();
            if (r.Width <= 0 || r.Height <= 0)
            {
                gp.AddRectangle(r);
                return gp;
            }
            int d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            if (d <= 1)
            {
                gp.AddRectangle(r);
                return gp;
            }
            gp.AddArc(r.X, r.Y, d, d, 180, 90);
            gp.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            gp.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            gp.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            gp.CloseFigure();
            return gp;
        }
    }

    public class RoKHeaderBar : Control
    {
        public string TitleText { get; set; }
        public string SubtitleText { get; set; }
        public Image IconImage { get; set; }
        public bool ShowMasterToggle { get; set; }
        public string MasterOnText { get; set; }
        public string MasterOffText { get; set; }

        private bool _masterChecked;
        private bool _hoverToggle;
        private Rectangle _toggleRect;

        public event EventHandler MasterCheckedChanged;

        public bool MasterChecked
        {
            get { return _masterChecked; }
            set
            {
                if (_masterChecked != value)
                {
                    _masterChecked = value;
                    Invalidate();
                    if (MasterCheckedChanged != null) MasterCheckedChanged(this, EventArgs.Empty);
                }
            }
        }

        public void SetMasterCheckedSilent(bool value)
        {
            _masterChecked = value;
            Invalidate();
        }

        public RoKHeaderBar()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            BackColor = Theme.Canvas;
            ShowMasterToggle = true;
            MasterOnText = "Dang bat";
            MasterOffText = "Dang tat";
            Height = 48;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            bool hv = ShowMasterToggle && _toggleRect.Contains(e.Location);
            if (hv != _hoverToggle)
            {
                _hoverToggle = hv;
                Cursor = hv ? Cursors.Hand : Cursors.Default;
                Invalidate();
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_hoverToggle)
            {
                _hoverToggle = false;
                Cursor = Cursors.Default;
                Invalidate();
            }
        }

        protected override void OnMouseClick(MouseEventArgs e)
        {
            base.OnMouseClick(e);
            if (e.Button == MouseButtons.Left && ShowMasterToggle && _toggleRect.Contains(e.Location))
            {
                MasterChecked = !_masterChecked;
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            g.Clear(BackColor);

            int leftX = 2;
            if (IconImage != null)
            {
                g.DrawImage(IconImage, 2, 4, 22, 22);
                leftX = 30;
            }

            int rightPad = ShowMasterToggle ? 116 : 4;
            _toggleRect = ShowMasterToggle ? new Rectangle(Width - 110, 4, 108, 28) : Rectangle.Empty;

            int availW = Math.Max(60, Width - leftX - rightPad);
            using (Font tf = new Font("Segoe UI", 10.25f, FontStyle.Bold))
            {
                TextRenderer.DrawText(g, TitleText ?? "", tf, new Rectangle(leftX, 1, availW, 22), Theme.TextPrimary,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
            }

            if (!string.IsNullOrEmpty(SubtitleText))
            {
                using (Font sf = new Font("Segoe UI", 8.25f, FontStyle.Regular))
                {
                    TextRenderer.DrawText(g, SubtitleText, sf, new Rectangle(leftX, 23, Width - leftX - 4, 18), Theme.TextMuted,
                        TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                }
            }

            if (ShowMasterToggle)
            {
                string st = _masterChecked ? MasterOnText : MasterOffText;
                using (Font mf = new Font("Segoe UI", 8.25f, FontStyle.Regular))
                {
                    Color tc = _masterChecked ? Theme.TextPrimary : Theme.TextMuted;
                    TextRenderer.DrawText(g, st, mf, new Rectangle(_toggleRect.X, _toggleRect.Y, 68, 24), tc,
                        TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                }

                Rectangle pill = new Rectangle(_toggleRect.Right - 34, _toggleRect.Y + 4, 32, 16);
                Color pCol = _masterChecked ? Theme.Accent : Color.FromArgb(56, 65, 82);
                using (GraphicsPath pgp = Theme.RoundRect(pill, 8))
                using (SolidBrush pBr = new SolidBrush(pCol))
                {
                    g.FillPath(pBr, pgp);
                }
                int kx = _masterChecked ? (pill.Right - 14) : (pill.X + 2);
                using (SolidBrush kBr = new SolidBrush(Color.White))
                {
                    g.FillEllipse(kBr, kx, pill.Y + 2, 12, 12);
                }
            }

            using (Pen div = new Pen(Theme.Divider, 1f))
            {
                g.DrawLine(div, 0, Height - 1, Width, Height - 1);
            }
        }
    }

    public class RoKCheckRow : Control
    {
        public string Title { get; set; }
        public string Subtitle { get; set; }
        public Image IconImage { get; set; }
        public bool IsRadio { get; set; }
        public bool Boxed { get; set; }
        public bool CompactMode { get; set; }
        public Color CheckAccent { get; set; }

        private bool _checked;
        private bool _hover;

        public event EventHandler CheckedChanged;

        public bool Checked
        {
            get { return _checked; }
            set
            {
                if (_checked != value)
                {
                    _checked = value;
                    Invalidate();
                    if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
                }
            }
        }

        public void SetCheckedSilent(bool value)
        {
            _checked = value;
            Invalidate();
        }

        public RoKCheckRow()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            BackColor = Theme.Canvas;
            Cursor = Cursors.Hand;
            Height = 32;
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnMouseClick(MouseEventArgs e)
        {
            base.OnMouseClick(e);
            if (e.Button != MouseButtons.Left) return;
            if (IsRadio)
            {
                if (!_checked) Checked = true;
            }
            else
            {
                Checked = !_checked;
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            g.Clear(BackColor);

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            if (Boxed || _hover)
            {
                Color bg = _hover ? Theme.SurfaceHov : Theme.Surface;
                using (GraphicsPath gp = Theme.RoundRect(r, 5))
                using (SolidBrush br = new SolidBrush(bg))
                {
                    g.FillPath(br, gp);
                    if (Boxed)
                    {
                        using (Pen p = new Pen(_checked ? Color.FromArgb(110, Theme.Accent) : Theme.Border, 1f))
                        {
                            g.DrawPath(p, gp);
                        }
                    }
                }
            }

            bool hasSub = !string.IsNullOrEmpty(Subtitle) && Height >= 38;
            int chkSz = CompactMode ? 14 : (Height >= 28 ? 18 : 16);
            int chkX = CompactMode ? 5 : 8;
            int boxY = hasSub ? 9 : (Height - chkSz) / 2;
            Rectangle chk = new Rectangle(chkX, boxY, chkSz, chkSz);
            Color actCol = (CheckAccent.A > 0) ? CheckAccent : Theme.Accent;

            if (IsRadio)
            {
                using (SolidBrush bgBr = new SolidBrush(Color.FromArgb(16, 19, 27)))
                using (Pen rp = new Pen(_checked ? actCol : Color.FromArgb(92, 104, 126), 1.5f))
                {
                    g.FillEllipse(bgBr, chk);
                    g.DrawEllipse(rp, chk);
                }
                if (_checked)
                {
                    using (SolidBrush db = new SolidBrush(actCol))
                    {
                        g.FillEllipse(db, chk.X + 4, chk.Y + 4, chkSz - 8, chkSz - 8);
                    }
                }
            }
            else
            {
                using (GraphicsPath cgp = Theme.RoundRect(chk, CompactMode ? 3 : 4))
                {
                    if (_checked)
                    {
                        using (SolidBrush cb = new SolidBrush(actCol))
                        {
                            g.FillPath(cb, cgp);
                        }
                        using (Pen wp = new Pen(Color.White, 1.75f))
                        {
                            wp.StartCap = LineCap.Round;
                            wp.EndCap = LineCap.Round;
                            if (CompactMode)
                            {
                                g.DrawLines(wp, new Point[] {
                                    new Point(chk.X + 3, chk.Y + 7),
                                    new Point(chk.X + 6, chk.Y + 10),
                                    new Point(chk.X + 11, chk.Y + 4)
                                });
                            }
                            else
                            {
                                g.DrawLines(wp, new Point[] {
                                    new Point(chk.X + 3, chk.Y + 8),
                                    new Point(chk.X + 7, chk.Y + 12),
                                    new Point(chk.X + 13, chk.Y + 4)
                                });
                            }
                        }
                    }
                    else
                    {
                        using (SolidBrush ub = new SolidBrush(Color.FromArgb(14, 18, 26)))
                        using (Pen up = new Pen(_hover ? Color.FromArgb(110, 130, 162) : Color.FromArgb(74, 88, 112), 1.2f))
                        {
                            g.FillPath(ub, cgp);
                            g.DrawPath(up, cgp);
                        }
                    }
                }
            }

            int textX = CompactMode ? 23 : (Height >= 28 ? 32 : 30);
            if (IconImage != null)
            {
                int icoSz = CompactMode ? 15 : (Height >= 28 ? 22 : (Height >= 26 ? 20 : 18));
                int iy = hasSub ? 8 : (Height - icoSz) / 2;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(IconImage, textX, iy, icoSz, icoSz);
                textX += CompactMode ? 18 : (Height >= 28 ? 27 : (Height >= 26 ? 25 : 23));
            }

            int availW = Math.Max(30, Width - textX - (CompactMode ? 2 : 6));
            Color tCol = CompactMode
                ? (_checked ? Color.FromArgb(110, 231, 183) : (_hover ? Color.White : Color.FromArgb(226, 232, 240)))
                : (_checked ? Theme.TextPrimary : Color.FromArgb(203, 213, 225));

            if (hasSub)
            {
                using (Font tf = new Font("Segoe UI", 8.75f, FontStyle.Regular))
                using (Font sf = new Font("Segoe UI", 7.85f, FontStyle.Regular))
                {
                    TextRenderer.DrawText(g, Title ?? "", tf, new Rectangle(textX, 5, availW, 18), tCol,
                        TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                    TextRenderer.DrawText(g, Subtitle, sf, new Rectangle(textX, 22, availW, 16), Theme.TextMuted,
                        TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                }
            }
            else
            {
                using (Font tf = new Font("Segoe UI", CompactMode ? 8.0f : 8.75f, CompactMode ? FontStyle.Bold : FontStyle.Regular))
                {
                    TextRenderer.DrawText(g, Title ?? "", tf, new Rectangle(textX, 0, availW, Height), tCol,
                        TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                }
            }
        }
    }

    public class RoKChip : Control
    {
        private bool _active;
        private bool _hover;

        public Color AccentColor { get; set; }

        public bool IsActive
        {
            get { return _active; }
            set { _active = value; Invalidate(); }
        }

        public RoKChip()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            SetStyle(ControlStyles.StandardDoubleClick, false);
            BackColor = Theme.Canvas;
            Cursor = Cursors.Hand;
            Height = 24;
            Width = 64;
        }

        protected override void OnEnabledChanged(EventArgs e)
        {
            base.OnEnabledChanged(e);
            Cursor = Enabled ? Cursors.Hand : Cursors.Default;
            Invalidate();
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            g.Clear(BackColor);

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            Color actBorder = (AccentColor.A > 0) ? AccentColor : Theme.Accent;
            Color actFill = (AccentColor.A > 0)
                ? Color.FromArgb(
                    22 + (AccentColor.R * 28 / 100),
                    25 + (AccentColor.G * 28 / 100),
                    34 + (AccentColor.B * 28 / 100))
                : Theme.AccentSoft;

            Color fill, border, fg;
            if (!Enabled)
            {
                fill = _active ? Color.FromArgb(30, 35, 48) : Color.FromArgb(22, 26, 36);
                border = _active ? Color.FromArgb(62, 74, 96) : Color.FromArgb(34, 40, 54);
                fg = _active ? Color.FromArgb(128, 140, 160) : Color.FromArgb(78, 88, 106);
            }
            else
            {
                fill = _active ? actFill : (_hover ? Theme.SurfaceHov : Theme.Surface);
                border = _active ? actBorder : Theme.Border;
                fg = _active ? Color.White : (_hover ? Theme.TextPrimary : Theme.TextMuted);
            }

            using (GraphicsPath gp = Theme.RoundRect(r, 4))
            using (SolidBrush br = new SolidBrush(fill))
            using (Pen pen = new Pen(border, _active && Enabled ? 1.25f : 1f))
            {
                g.FillPath(br, gp);
                g.DrawPath(pen, gp);
            }

            using (Font f = new Font("Segoe UI", 8.0f, (_active && Enabled) ? FontStyle.Bold : FontStyle.Regular))
            {
                TextRenderer.DrawText(g, Text ?? "", f, r, fg,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
            }
        }
    }

    public class RoKNumberInput : UserControl
    {
        private TextBox _tb;
        private long _min = 0;
        private long _max = 10000000;
        private long _inc = 1;
        private long _val = 1;
        private string _suffix = "";
        private bool _thousands = false;
        private int _hoverZone = 0;

        public event EventHandler ValueChanged;

        public long Minimum { get { return _min; } set { _min = value; if (_val < _min) Value = _min; } }
        public long Maximum { get { return _max; } set { _max = value; if (_val > _max) Value = _max; } }
        public long Increment { get { return _inc; } set { _inc = Math.Max(1, value); } }
        public string Suffix { get { return _suffix; } set { _suffix = value ?? ""; LayoutInner(); Invalidate(); } }
        public bool ThousandsSeparator { get { return _thousands; } set { _thousands = value; SyncTextFromVal(); } }

        public long Value
        {
            get { CommitTypedText(false); return _val; }
            set
            {
                long clamped = Math.Max(_min, Math.Min(_max, value));
                bool changed = (_val != clamped);
                _val = clamped;
                SyncTextFromVal();
                Invalidate();
                if (changed && ValueChanged != null) ValueChanged(this, EventArgs.Empty);
            }
        }

        public new string Text
        {
            get { return _tb != null ? _tb.Text : _val.ToString(); }
            set { if (_tb != null) _tb.Text = value; CommitTypedText(true); }
        }

        public void SetValueSilent(long value)
        {
            long clamped = Math.Max(_min, Math.Min(_max, value));
            _val = clamped;
            if (_tb != null)
            {
                _tb.Text = _thousands ? _val.ToString("N0", CultureInfo.InvariantCulture) : _val.ToString();
            }
            Invalidate();
        }

        public RoKNumberInput()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            SetStyle(ControlStyles.StandardDoubleClick, false);
            BackColor = Theme.Canvas;
            Size = new Size(124, 26);

            _tb = new TextBox();
            _tb.BorderStyle = BorderStyle.None;
            _tb.BackColor = Color.FromArgb(15, 18, 26);
            _tb.ForeColor = Theme.TextPrimary;
            _tb.Font = new Font("Segoe UI", 8.75f, FontStyle.Bold);
            _tb.TextAlign = HorizontalAlignment.Center;
            _tb.Text = "1";
            _tb.GotFocus += (s, e) => { _tb.Text = _val.ToString(); _tb.SelectAll(); Invalidate(); };
            _tb.LostFocus += (s, e) => { CommitTypedText(true); Invalidate(); };
            _tb.KeyDown += (s, e) =>
            {
                if (e.KeyCode == Keys.Up) { Value = _val + _inc; e.Handled = true; }
                else if (e.KeyCode == Keys.Down) { Value = _val - _inc; e.Handled = true; }
                else if (e.KeyCode == Keys.Enter) { CommitTypedText(true); e.SuppressKeyPress = true; }
            };
            Controls.Add(_tb);
            LayoutInner();
        }

        private void SyncTextFromVal()
        {
            if (_tb == null) return;
            if (_tb.Focused) _tb.Text = _val.ToString();
            else _tb.Text = _thousands ? _val.ToString("N0", CultureInfo.InvariantCulture) : _val.ToString();
        }

        public void CommitTypedText(bool fireEvent)
        {
            if (_tb == null) return;
            string digits = "";
            foreach (char c in _tb.Text)
            {
                if (char.IsDigit(c)) digits += c;
            }
            if (digits.Length > 0)
            {
                long parsed;
                if (long.TryParse(digits, out parsed))
                {
                    long clamped = Math.Max(_min, Math.Min(_max, parsed));
                    bool changed = (_val != clamped);
                    _val = clamped;
                    if (!_tb.Focused) SyncTextFromVal();
                    if (changed && fireEvent && ValueChanged != null) ValueChanged(this, EventArgs.Empty);
                }
            }
            else if (!_tb.Focused)
            {
                SyncTextFromVal();
            }
        }

        protected override void OnEnabledChanged(EventArgs e)
        {
            base.OnEnabledChanged(e);
            if (_tb != null)
            {
                _tb.Enabled = Enabled;
                _tb.ForeColor = Enabled ? Theme.TextPrimary : Color.FromArgb(88, 98, 118);
                _tb.BackColor = Enabled ? Color.FromArgb(15, 18, 26) : Color.FromArgb(20, 23, 32);
            }
            Invalidate();
        }

        protected override void OnResize(EventArgs e) { base.OnResize(e); LayoutInner(); }

        private int SuffixWidth()
        {
            if (string.IsNullOrEmpty(_suffix)) return 0;
            return Math.Min(36, _suffix.Length * 7 + 8);
        }

        private void LayoutInner()
        {
            if (_tb == null) return;
            int btnW = 24;
            int sufW = SuffixWidth();
            int tbX = btnW + 2;
            int tbW = Math.Max(26, Width - (btnW * 2) - sufW - 4);
            int tbY = Math.Max(3, (Height - _tb.PreferredHeight) / 2);
            _tb.Location = new Point(tbX, tbY);
            _tb.Width = tbW;
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            if (!Enabled) return;
            if (e.Delta > 0) Value = _val + _inc;
            else if (e.Delta < 0) Value = _val - _inc;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (!Enabled) return;
            int hz = 0;
            if (e.X <= 24) hz = 1;
            else if (e.X >= Width - 24) hz = 2;
            if (hz != _hoverZone)
            {
                _hoverZone = hz;
                Cursor = hz > 0 ? Cursors.Hand : Cursors.Default;
                Invalidate();
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_hoverZone != 0) { _hoverZone = 0; Cursor = Cursors.Default; Invalidate(); }
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (!Enabled || e.Button != MouseButtons.Left) return;
            CommitTypedText(false);
            if (e.X <= 24) Value = _val - _inc;
            else if (e.X >= Width - 24) Value = _val + _inc;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            g.Clear(BackColor);

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            bool foc = (Enabled && _tb != null && _tb.Focused);
            Color bgCol = Enabled ? Color.FromArgb(15, 18, 26) : Color.FromArgb(20, 23, 32);
            Color bdCol = !Enabled ? Color.FromArgb(35, 41, 55) : (foc ? Theme.Accent : Theme.Border);
            using (GraphicsPath gp = Theme.RoundRect(r, 4))
            using (SolidBrush bg = new SolidBrush(bgCol))
            using (Pen pen = new Pen(bdCol, 1f))
            {
                g.FillPath(bg, gp);
                g.DrawPath(pen, gp);
            }

            Rectangle leftBtn = new Rectangle(1, 1, 23, Height - 2);
            Rectangle rightBtn = new Rectangle(Width - 24, 1, 23, Height - 2);
            if (Enabled && _hoverZone == 1) using (SolidBrush hb = new SolidBrush(Theme.SurfaceHov)) g.FillRectangle(hb, leftBtn);
            if (Enabled && _hoverZone == 2) using (SolidBrush hb = new SolidBrush(Theme.SurfaceHov)) g.FillRectangle(hb, rightBtn);

            using (Pen sep = new Pen(Theme.Divider, 1f))
            {
                g.DrawLine(sep, 24, 4, 24, Height - 5);
                g.DrawLine(sep, Width - 25, 4, Width - 25, Height - 5);
            }

            Color glyphColL = !Enabled ? Color.FromArgb(68, 76, 94) : (_hoverZone == 1 ? Color.White : Theme.TextMuted);
            Color glyphColR = !Enabled ? Color.FromArgb(68, 76, 94) : (_hoverZone == 2 ? Color.White : Theme.TextMuted);
            using (Font bf = new Font("Segoe UI", 9.5f, FontStyle.Regular))
            {
                TextRenderer.DrawText(g, "-", bf, leftBtn, glyphColL, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
                TextRenderer.DrawText(g, "+", bf, rightBtn, glyphColR, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            }

            if (!string.IsNullOrEmpty(_suffix))
            {
                int sw = SuffixWidth();
                Rectangle sr = new Rectangle(Width - 25 - sw, 0, sw, Height);
                using (Font sf = new Font("Segoe UI", 7.75f, FontStyle.Regular))
                {
                    TextRenderer.DrawText(g, _suffix, sf, sr, Enabled ? Theme.TextMuted : Color.FromArgb(72, 82, 100), TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                }
            }
        }
    }

    public class RoKDecimalInput : Control
    {
        private TextBox _tb;
        private double _val = 0.0;
        private double _min = 0.0;
        private double _max = 999999.0;
        private double _inc = 1.0;
        private string _suffix = "M";
        private int _hoverZone = 0;
        private bool _internalSync = false;

        public event EventHandler ValueChanged;
        public event EventHandler BoxGotFocus;

        public double Minimum { get { return _min; } set { _min = value; if (_val < _min) Value = _min; } }
        public double Maximum { get { return _max; } set { _max = value; if (_val > _max) Value = _max; } }
        public double Increment { get { return _inc; } set { _inc = value > 0 ? value : 1.0; } }
        public string Suffix { get { return _suffix; } set { _suffix = value ?? ""; LayoutInner(); Invalidate(); } }

        public Color TextForeColor
        {
            get { return _tb != null ? _tb.ForeColor : Theme.TextPrimary; }
            set { if (_tb != null) _tb.ForeColor = value; }
        }

        public double Value
        {
            get { return _val; }
            set
            {
                double v = Math.Round(Math.Max(_min, Math.Min(_max, value)), 2);
                bool changed = Math.Abs(_val - v) > 0.0001;
                _val = v;
                SyncTextFromVal();
                Invalidate();
                if (changed && ValueChanged != null) ValueChanged(this, EventArgs.Empty);
            }
        }

        public void SetValueSilent(double value)
        {
            _val = Math.Round(Math.Max(_min, Math.Min(_max, value)), 2);
            SyncTextFromVal();
            Invalidate();
        }

        private string FormatVal(double v)
        {
            if (Math.Abs(v - Math.Round(v)) < 0.001) return ((long)Math.Round(v)).ToString(CultureInfo.InvariantCulture);
            return Math.Round(v, 2).ToString("0.##", CultureInfo.InvariantCulture);
        }

        private void SyncTextFromVal()
        {
            if (_tb == null) return;
            _internalSync = true;
            try { _tb.Text = FormatVal(_val); }
            finally { _internalSync = false; }
        }

        public RoKDecimalInput()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            SetStyle(ControlStyles.StandardDoubleClick, false);
            BackColor = Theme.Canvas;
            Size = new Size(124, 26);

            _tb = new TextBox();
            _tb.BorderStyle = BorderStyle.None;
            _tb.BackColor = Color.FromArgb(15, 18, 26);
            _tb.ForeColor = Theme.TextPrimary;
            _tb.Font = new Font("Segoe UI", 9.25f, FontStyle.Bold);
            _tb.TextAlign = HorizontalAlignment.Center;
            _tb.Text = "0";
            _tb.GotFocus += (s, e) =>
            {
                if (BoxGotFocus != null) BoxGotFocus(this, EventArgs.Empty);
                _tb.SelectAll();
                Invalidate();
            };
            _tb.MouseUp += (s, e) =>
            {
                if (_tb.Text.Trim() == "0" && _tb.SelectionLength == 0) _tb.SelectAll();
            };
            _tb.LostFocus += (s, e) =>
            {
                ParseLiveText(true, true);
                Invalidate();
            };
            _tb.TextChanged += (s, e) =>
            {
                if (_internalSync) return;
                ParseLiveText(false, true);
            };
            _tb.KeyDown += (s, e) =>
            {
                double step = ((Control.ModifierKeys & Keys.Shift) != 0) ? (_inc * 10.0) : _inc;
                if (e.KeyCode == Keys.Up) { Value = _val + step; e.Handled = true; }
                else if (e.KeyCode == Keys.Down) { Value = _val - step; e.Handled = true; }
                else if (e.KeyCode == Keys.Enter) { ParseLiveText(true, true); e.SuppressKeyPress = true; }
            };
            Controls.Add(_tb);
            LayoutInner();
        }

        private void ParseLiveText(bool normalizeText, bool fireEvent)
        {
            if (_tb == null) return;
            string raw = (_tb.Text ?? "").Trim().Replace(",", ".");
            double mult = 1.0;
            if (raw.EndsWith("B", StringComparison.OrdinalIgnoreCase)) { mult = 1000.0; raw = raw.Substring(0, raw.Length - 1).Trim(); }
            else if (raw.EndsWith("K", StringComparison.OrdinalIgnoreCase)) { mult = 0.001; raw = raw.Substring(0, raw.Length - 1).Trim(); }
            else if (raw.EndsWith("M", StringComparison.OrdinalIgnoreCase)) { raw = raw.Substring(0, raw.Length - 1).Trim(); }

            double parsed = 0.0;
            bool ok = (raw.Length == 0) || double.TryParse(raw, NumberStyles.Any, CultureInfo.InvariantCulture, out parsed);
            if (ok)
            {
                double clamped = Math.Round(Math.Max(_min, Math.Min(_max, parsed * mult)), 2);
                bool changed = Math.Abs(_val - clamped) > 0.0001;
                _val = clamped;
                if (normalizeText) SyncTextFromVal();
                if (changed && fireEvent && ValueChanged != null) ValueChanged(this, EventArgs.Empty);
            }
            else if (normalizeText)
            {
                SyncTextFromVal();
            }
        }

        protected override void OnResize(EventArgs e) { base.OnResize(e); LayoutInner(); }

        private int SuffixWidth()
        {
            if (string.IsNullOrEmpty(_suffix)) return 0;
            return Math.Min(34, _suffix.Length * 7 + 8);
        }

        private void LayoutInner()
        {
            if (_tb == null) return;
            int btnW = 25;
            int sufW = SuffixWidth();
            int tbX = btnW + 2;
            int tbW = Math.Max(26, Width - (btnW * 2) - sufW - 4);
            int tbY = Math.Max(3, (Height - _tb.PreferredHeight) / 2);
            _tb.Location = new Point(tbX, tbY);
            _tb.Width = tbW;
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            if (!Enabled) return;
            if (BoxGotFocus != null) BoxGotFocus(this, EventArgs.Empty);
            double step = _inc * 5.0;
            if (e.Delta > 0) Value = _val + step;
            else if (e.Delta < 0) Value = _val - step;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (!Enabled) return;
            int hz = 0;
            if (e.X <= 25) hz = 1;
            else if (e.X >= Width - 25) hz = 2;
            if (hz != _hoverZone)
            {
                _hoverZone = hz;
                Cursor = hz > 0 ? Cursors.Hand : Cursors.Default;
                Invalidate();
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_hoverZone != 0) { _hoverZone = 0; Cursor = Cursors.Default; Invalidate(); }
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (!Enabled || e.Button != MouseButtons.Left) return;
            if (BoxGotFocus != null) BoxGotFocus(this, EventArgs.Empty);
            ParseLiveText(false, false);
            double step = ((Control.ModifierKeys & Keys.Shift) != 0) ? (_inc * 10.0) : _inc;
            if (e.X <= 25) Value = _val - step;
            else if (e.X >= Width - 25) Value = _val + step;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            g.Clear(BackColor);

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            bool foc = (Enabled && _tb != null && _tb.Focused);
            Color bgCol = Color.FromArgb(15, 18, 26);
            Color bdCol = foc ? Theme.Accent : Theme.Border;
            using (GraphicsPath gp = Theme.RoundRect(r, 4))
            using (SolidBrush bg = new SolidBrush(bgCol))
            using (Pen pen = new Pen(bdCol, 1f))
            {
                g.FillPath(bg, gp);
                g.DrawPath(pen, gp);
            }

            Rectangle leftBtn = new Rectangle(1, 1, 24, Height - 2);
            Rectangle rightBtn = new Rectangle(Width - 25, 1, 24, Height - 2);
            if (Enabled && _hoverZone == 1) using (SolidBrush hb = new SolidBrush(Theme.SurfaceHov)) g.FillRectangle(hb, leftBtn);
            if (Enabled && _hoverZone == 2) using (SolidBrush hb = new SolidBrush(Theme.SurfaceHov)) g.FillRectangle(hb, rightBtn);

            using (Pen sep = new Pen(Theme.Divider, 1f))
            {
                g.DrawLine(sep, 25, 4, 25, Height - 5);
                g.DrawLine(sep, Width - 26, 4, Width - 26, Height - 5);
            }

            Color glyphColL = _hoverZone == 1 ? Color.White : Theme.TextMuted;
            Color glyphColR = _hoverZone == 2 ? Color.White : Theme.TextMuted;
            using (Font bf = new Font("Segoe UI", 9.5f, FontStyle.Bold))
            {
                TextRenderer.DrawText(g, "-", bf, leftBtn, glyphColL, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
                TextRenderer.DrawText(g, "+", bf, rightBtn, glyphColR, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            }

            if (!string.IsNullOrEmpty(_suffix))
            {
                int sw = SuffixWidth();
                Rectangle sr = new Rectangle(Width - 26 - sw, 0, sw, Height);
                using (Font sf = new Font("Segoe UI", 7.75f, FontStyle.Bold))
                {
                    TextRenderer.DrawText(g, _suffix, sf, sr, Theme.TextMuted, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                }
            }
        }
    }

    public class DarkMenuColorTable : ProfessionalColorTable
    {
        public override Color ToolStripDropDownBackground { get { return Theme.Surface; } }
        public override Color ImageMarginGradientBegin { get { return Theme.Surface; } }
        public override Color ImageMarginGradientMiddle { get { return Theme.Surface; } }
        public override Color ImageMarginGradientEnd { get { return Theme.Surface; } }
        public override Color MenuBorder { get { return Theme.Border; } }
        public override Color MenuItemBorder { get { return Color.FromArgb(59, 130, 246); } }
        public override Color MenuItemSelected { get { return Theme.AccentSoft; } }
        public override Color MenuItemSelectedGradientBegin { get { return Theme.AccentSoft; } }
        public override Color MenuItemSelectedGradientEnd { get { return Theme.AccentSoft; } }
        public override Color MenuItemPressedGradientBegin { get { return Theme.SurfaceHov; } }
        public override Color MenuItemPressedGradientEnd { get { return Theme.SurfaceHov; } }
        public override Color SeparatorDark { get { return Theme.Divider; } }
        public override Color SeparatorLight { get { return Color.Transparent; } }
        public override Color CheckBackground { get { return Theme.AccentSoft; } }
        public override Color CheckSelectedBackground { get { return Theme.Accent; } }
        public override Color CheckPressedBackground { get { return Theme.Accent; } }
    }

    public class DarkMenuRenderer : ToolStripProfessionalRenderer
    {
        private static readonly ColorMatrix s_dimMatrix = new ColorMatrix(new float[][] {
            new float[] {0.35f, 0.35f, 0.35f, 0, 0},
            new float[] {0.35f, 0.35f, 0.35f, 0, 0},
            new float[] {0.35f, 0.35f, 0.35f, 0, 0},
            new float[] {0,     0,     0,     0.36f, 0},
            new float[] {0,     0,     0,     0, 1}
        });

        public DarkMenuRenderer() : base(new DarkMenuColorTable())
        {
            RoundedEdges = false;
        }

        protected override void OnRenderImageMargin(ToolStripRenderEventArgs e)
        {
            using (SolidBrush br = new SolidBrush(Theme.Surface))
            {
                e.Graphics.FillRectangle(br, e.AffectedBounds);
            }
        }

        protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e)
        {
            Rectangle r = new Rectangle(0, 0, e.AffectedBounds.Width - 1, e.AffectedBounds.Height - 1);
            using (Pen p = new Pen(Theme.Border, 1f))
            {
                e.Graphics.DrawRectangle(p, r);
            }
        }

        protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
        {
            int y = e.Item.Height / 2;
            int x1 = 6;
            int x2 = Math.Max(x1 + 1, e.Item.Width - 6);
            using (Pen p = new Pen(Theme.Divider, 1f))
            {
                e.Graphics.DrawLine(p, x1, y, x2, y);
            }
        }

        protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
        {
            if (!e.Item.Enabled)
            {
                return;
            }
            if (e.Item.Selected)
            {
                Rectangle r = new Rectangle(2, 1, Math.Max(1, e.Item.Width - 4), Math.Max(1, e.Item.Height - 2));
                using (SolidBrush br = new SolidBrush(Theme.AccentSoft))
                using (Pen p = new Pen(Color.FromArgb(59, 130, 246), 1f))
                {
                    e.Graphics.FillRectangle(br, r);
                    e.Graphics.DrawRectangle(p, r);
                }
            }
        }

        protected override void OnRenderItemImage(ToolStripItemImageRenderEventArgs e)
        {
            if (e.Image == null) return;
            if (!e.Item.Enabled)
            {
                using (ImageAttributes ia = new ImageAttributes())
                {
                    ia.SetColorMatrix(s_dimMatrix);
                    e.Graphics.DrawImage(e.Image, e.ImageRectangle, 0, 0, e.Image.Width, e.Image.Height, GraphicsUnit.Pixel, ia);
                }
            }
            else
            {
                e.Graphics.DrawImage(e.Image, e.ImageRectangle);
            }
        }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            if (!e.Item.Enabled)
            {
                e.TextColor = Color.FromArgb(95, 108, 128);
            }
            else if (e.Item.Selected)
            {
                e.TextColor = Color.White;
            }
            else
            {
                e.TextColor = Theme.TextPrimary;
            }
            base.OnRenderItemText(e);
        }
    }

    public class RoKSelectBox : Control
    {
        private readonly List<string> _items = new List<string>();
        private int _selectedIndex = -1;
        private bool _hover;
        private bool _menuOpen;

        public event EventHandler SelectedIndexChanged;

        public List<string> Items { get { return _items; } }

        public int SelectedIndex
        {
            get { return _selectedIndex; }
            set
            {
                int clamped = (_items.Count == 0) ? -1 : Math.Max(-1, Math.Min(_items.Count - 1, value));
                if (_selectedIndex != clamped)
                {
                    _selectedIndex = clamped;
                    Invalidate();
                    if (SelectedIndexChanged != null) SelectedIndexChanged(this, EventArgs.Empty);
                }
            }
        }

        public void SetSelectedIndexSilent(int value)
        {
            _selectedIndex = (_items.Count == 0) ? -1 : Math.Max(-1, Math.Min(_items.Count - 1, value));
            Invalidate();
        }

        public string SelectedItem
        {
            get { return (_selectedIndex >= 0 && _selectedIndex < _items.Count) ? _items[_selectedIndex] : ""; }
        }

        public override string Text
        {
            get { return SelectedItem; }
            set
            {
                int idx = _items.IndexOf(value ?? "");
                if (idx >= 0) SelectedIndex = idx;
            }
        }

        public RoKSelectBox()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI", 8.25f, FontStyle.Regular);
            Size = new Size(140, 25);
        }

        protected override void OnEnabledChanged(EventArgs e)
        {
            base.OnEnabledChanged(e);
            Cursor = Enabled ? Cursors.Hand : Cursors.Default;
            Invalidate();
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            if (!Enabled || _items.Count <= 1) return;
            if (e.Delta > 0 && _selectedIndex > 0) SelectedIndex = _selectedIndex - 1;
            else if (e.Delta < 0 && _selectedIndex < _items.Count - 1) SelectedIndex = _selectedIndex + 1;
        }

        protected override void OnMouseClick(MouseEventArgs e)
        {
            base.OnMouseClick(e);
            if (!Enabled || e.Button != MouseButtons.Left || _items.Count == 0) return;

            ContextMenuStrip menu = new ContextMenuStrip();
            menu.Renderer = new DarkMenuRenderer();
            menu.ShowImageMargin = false;
            menu.BackColor = Theme.Surface;
            menu.ForeColor = Theme.TextPrimary;
            menu.Font = new Font("Segoe UI", 8.5f, FontStyle.Regular);
            menu.AutoSize = true;
            menu.MinimumSize = new Size(Width, 0);

            for (int i = 0; i < _items.Count; i++)
            {
                int idxCap = i;
                bool isSel = (i == _selectedIndex);
                ToolStripMenuItem mi = new ToolStripMenuItem((isSel ? "\u2022  " : "    ") + _items[i]);
                if (isSel)
                {
                    mi.Font = new Font("Segoe UI", 8.5f, FontStyle.Bold);
                }
                mi.Click += (s, ev) => { SelectedIndex = idxCap; };
                menu.Items.Add(mi);
            }

            menu.Closed += (s, ev) =>
            {
                _menuOpen = false;
                Invalidate();
            };

            _menuOpen = true;
            Invalidate();
            menu.Show(this, new Point(0, Height + 1));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            g.Clear(BackColor);

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            Color fill = Enabled
                ? ((_hover || _menuOpen) ? Color.FromArgb(24, 29, 42) : Color.FromArgb(15, 18, 26))
                : Color.FromArgb(18, 21, 29);
            Color border = Enabled
                ? (_menuOpen ? Theme.Accent : (_hover ? Color.FromArgb(68, 80, 108) : Theme.Border))
                : Color.FromArgb(32, 37, 49);
            Color fg = Enabled ? Theme.TextPrimary : Color.FromArgb(92, 104, 124);

            using (GraphicsPath gp = Theme.RoundRect(r, 4))
            using (SolidBrush br = new SolidBrush(fill))
            using (Pen pen = new Pen(border, 1f))
            {
                g.FillPath(br, gp);
                g.DrawPath(pen, gp);
            }

            Rectangle tr = new Rectangle(8, 0, Math.Max(10, Width - 26), Height);
            TextRenderer.DrawText(g, SelectedItem, Font, tr, fg, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

            int cx = Width - 13;
            int cy = Height / 2;
            Color chevCol = Enabled ? ((_hover || _menuOpen) ? Color.White : Theme.TextMuted) : Color.FromArgb(72, 82, 98);
            using (Pen cp = new Pen(chevCol, 1.5f))
            {
                g.DrawLine(cp, cx - 3.5f, cy - 1.5f, cx, cy + 2f);
                g.DrawLine(cp, cx, cy + 2f, cx + 3.5f, cy - 1.5f);
            }
        }
    }

    public class RoKFuncGearButton : Control
    {
        private bool _hover;
        private bool _pressed;
        private bool _rowActive;

        public bool IsRowActive
        {
            get { return _rowActive; }
            set { if (_rowActive != value) { _rowActive = value; Invalidate(); } }
        }

        public RoKFuncGearButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            SetStyle(ControlStyles.StandardDoubleClick, false);
            Size = new Size(22, 21);
            Cursor = Cursors.Hand;
            BackColor = Color.FromArgb(18, 22, 32);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; _pressed = false; Invalidate(); }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) { _pressed = true; Invalidate(); } }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); if (_pressed) { _pressed = false; Invalidate(); } }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(BackColor);

            Rectangle r = new Rectangle(0, 0, Width - 1, Height - 1);
            Color fill = _pressed
                ? Color.FromArgb(37, 99, 235)
                : (_hover ? Color.FromArgb(30, 54, 96) : (_rowActive ? Color.FromArgb(22, 42, 74) : Color.FromArgb(20, 25, 37)));
            Color border = (_hover || _pressed)
                ? Color.FromArgb(96, 165, 250)
                : (_rowActive ? Color.FromArgb(52, 92, 148) : Color.FromArgb(42, 52, 72));
            Color cogCol = (_hover || _pressed)
                ? Color.White
                : (_rowActive ? Color.FromArgb(147, 197, 253) : Color.FromArgb(112, 165, 240));

            using (GraphicsPath gp = Theme.RoundRect(r, 4))
            using (SolidBrush br = new SolidBrush(fill))
            using (Pen bp = new Pen(border, 1f))
            {
                g.FillPath(br, gp);
                g.DrawPath(bp, gp);
            }

            float cx = (Width - 1) * 0.5f;
            float cy = (Height - 1) * 0.5f;
            using (Pen tp = new Pen(cogCol, 1.7f))
            {
                tp.StartCap = LineCap.Round;
                tp.EndCap = LineCap.Round;
                for (int i = 0; i < 6; i++)
                {
                    double a = (i * 60.0) * Math.PI / 180.0;
                    float x1 = cx + (float)(Math.Cos(a) * 3.4);
                    float y1 = cy + (float)(Math.Sin(a) * 3.4);
                    float x2 = cx + (float)(Math.Cos(a) * 5.6);
                    float y2 = cy + (float)(Math.Sin(a) * 5.6);
                    g.DrawLine(tp, x1, y1, x2, y2);
                }
            }
            using (SolidBrush ringBr = new SolidBrush(cogCol))
            using (SolidBrush holeBr = new SolidBrush(fill))
            {
                g.FillEllipse(ringBr, cx - 4.0f, cy - 4.0f, 8.0f, 8.0f);
                g.FillEllipse(holeBr, cx - 1.9f, cy - 1.9f, 3.8f, 3.8f);
            }
        }
    }

    public class RoKDarkScrollBar : Control
    {
        private int _value;
        private int _viewportHeight = 100;
        private int _contentHeight = 100;
        private bool _hover;
        private bool _dragging;
        private int _dragStartY;
        private int _dragStartVal;

        public event EventHandler ValueChanged;

        public int ViewportHeight
        {
            get { return _viewportHeight; }
            set { _viewportHeight = Math.Max(1, value); ClampValue(); Invalidate(); }
        }

        public int ContentHeight
        {
            get { return _contentHeight; }
            set { _contentHeight = Math.Max(1, value); ClampValue(); Invalidate(); }
        }

        public int MaximumOffset
        {
            get { return Math.Max(0, _contentHeight - _viewportHeight); }
        }

        public int Value
        {
            get { return _value; }
            set
            {
                int cl = Math.Max(0, Math.Min(MaximumOffset, value));
                if (_value != cl)
                {
                    _value = cl;
                    Invalidate();
                    if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
                }
            }
        }

        private void ClampValue()
        {
            int cl = Math.Max(0, Math.Min(MaximumOffset, _value));
            if (_value != cl)
            {
                _value = cl;
                if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
            }
        }

        public RoKDarkScrollBar()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
            Width = 6;
            BackColor = Color.FromArgb(14, 18, 27);
            Cursor = Cursors.Hand;
        }

        private Rectangle GetThumbRect()
        {
            int trackH = Math.Max(10, Height - 4);
            if (_contentHeight <= _viewportHeight)
            {
                return new Rectangle(1, 2, Math.Max(2, Width - 2), trackH);
            }
            int thumbH = Math.Max(28, (int)Math.Round(trackH * (_viewportHeight / (double)_contentHeight)));
            thumbH = Math.Min(trackH, thumbH);
            int maxOff = MaximumOffset;
            int travel = Math.Max(0, trackH - thumbH);
            int ty = 2 + ((maxOff > 0) ? (int)Math.Round(travel * (_value / (double)maxOff)) : 0);
            return new Rectangle(1, ty, Math.Max(2, Width - 2), thumbH);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left || MaximumOffset <= 0) return;
            Rectangle th = GetThumbRect();
            if (th.Contains(e.Location))
            {
                _dragging = true;
                _dragStartY = e.Y;
                _dragStartVal = _value;
                Capture = true;
                Invalidate();
            }
            else
            {
                int trackH = Math.Max(10, Height - 4);
                int travel = Math.Max(1, trackH - th.Height);
                double ratio = (e.Y - 2 - th.Height * 0.5) / travel;
                Value = (int)Math.Round(ratio * MaximumOffset);
                _dragging = true;
                _dragStartY = e.Y;
                _dragStartVal = _value;
                Capture = true;
                Invalidate();
            }
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (!_dragging || MaximumOffset <= 0) return;
            Rectangle th = GetThumbRect();
            int trackH = Math.Max(10, Height - 4);
            int travel = Math.Max(1, trackH - th.Height);
            int dy = e.Y - _dragStartY;
            int deltaVal = (int)Math.Round((dy / (double)travel) * MaximumOffset);
            Value = _dragStartVal + deltaVal;
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (_dragging)
            {
                _dragging = false;
                Capture = false;
                Invalidate();
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(BackColor);
            if (_contentHeight <= _viewportHeight) return;

            Rectangle track = new Rectangle(1, 2, Math.Max(2, Width - 2), Math.Max(6, Height - 4));
            using (GraphicsPath tgp = Theme.RoundRect(track, 3))
            using (SolidBrush tbr = new SolidBrush(Color.FromArgb(20, 26, 38)))
            {
                g.FillPath(tbr, tgp);
            }

            Rectangle th = GetThumbRect();
            Color thCol = _dragging
                ? Color.FromArgb(96, 165, 250)
                : (_hover ? Color.FromArgb(100, 130, 180) : Color.FromArgb(58, 76, 110));
            using (GraphicsPath gp = Theme.RoundRect(th, 3))
            using (SolidBrush br = new SolidBrush(thCol))
            {
                g.FillPath(br, gp);
            }
        }
    }
}
"@
    Add-Type -TypeDefinition $minUiCs -ReferencedAssemblies System.Windows.Forms, System.Drawing -IgnoreWarnings -ErrorAction Stop
}

$script:UiCanvas      = [System.Drawing.Color]::FromArgb(19, 22, 31)
$script:UiSurface     = [System.Drawing.Color]::FromArgb(26, 30, 42)
$script:UiBorder      = [System.Drawing.Color]::FromArgb(43, 50, 68)
$script:UiPrimaryBlue = [System.Drawing.Color]::FromArgb(37, 99, 235)
$script:UiTextPrimary = [System.Drawing.Color]::FromArgb(241, 245, 249)
$script:UiTextSub     = [System.Drawing.Color]::FromArgb(198, 208, 224)
$script:UiTextMuted   = [System.Drawing.Color]::FromArgb(142, 154, 174)
$script:UiAccentFarm  = $script:UiPrimaryBlue
$script:UiAccentArmy  = $script:UiPrimaryBlue
$script:UiAccentBuild = $script:UiPrimaryBlue

if (-not (Get-Command Style-DarkGrid -ErrorAction SilentlyContinue)) {
    function Style-DarkGrid($g, [bool]$multiSelect = $false) {
        $g.BackgroundColor = [System.Drawing.Color]::FromArgb(15, 18, 26)
        $g.BorderStyle = "FixedSingle"
        $g.CellBorderStyle = "SingleHorizontal"
        $g.GridColor = [System.Drawing.Color]::FromArgb(34, 40, 54)
        $g.EnableHeadersVisualStyles = $false
        $g.ColumnHeadersBorderStyle = "Single"
        $g.ColumnHeadersHeight = 26
        $g.ColumnHeadersHeightSizeMode = "DisableResizing"
        $g.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(24, 28, 40)
        $g.ColumnHeadersDefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
        $g.ColumnHeadersDefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(24, 28, 40)
        $g.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
        $g.DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(17, 20, 29)
        $g.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(226, 232, 240)
        $g.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(32, 52, 88)
        $g.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
        $g.DefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
        $g.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(20, 24, 34)
        $g.RowHeadersVisible = $false
        $g.AllowUserToAddRows = $false
        $g.AllowUserToDeleteRows = $false
        $g.AllowUserToResizeRows = $false
        $g.ReadOnly = $true
        $g.SelectionMode = "FullRowSelect"
        $g.MultiSelect = $multiSelect
        $g.RowTemplate.Height = 24
        Enable-ControlDoubleBuffer $g
    }
}

if (-not (Get-Command New-FlatButton -ErrorAction SilentlyContinue)) {
    function New-FlatButton($text, $x, $y, $w, $h, $bgColor, $fgColor) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text
        $b.UseMnemonic = $false
        $b.Location = New-Object System.Drawing.Point($x, $y)
        $b.Size = New-Object System.Drawing.Size($w, $h)
        $b.FlatStyle = "Flat"
        $b.FlatAppearance.BorderColor = $script:UiBorder
        $b.FlatAppearance.BorderSize = 1
        $b.BackColor = $bgColor
        $b.ForeColor = $fgColor
        $b.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Regular)
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        return $b
    }
}

function New-MinimalButton([string]$text, [int]$x, [int]$y, [int]$w, [int]$h, [bool]$isPrimary = $false) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.UseMnemonic = $false
    $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, $h)
    $b.FlatStyle = "Flat"
    $b.FlatAppearance.BorderSize = 1
    if ($isPrimary) {
        $b.BackColor = $script:UiPrimaryBlue
        $b.ForeColor = [System.Drawing.Color]::White
        $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(59, 130, 246)
        $b.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    } else {
        $b.BackColor = $script:UiSurface
        $b.ForeColor = [System.Drawing.Color]::FromArgb(214, 222, 235)
        $b.FlatAppearance.BorderColor = $script:UiBorder
        $b.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Regular)
    }
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $b
}

function Initialize-ModernDialog($dlg, [string]$title, [int]$clientW, [int]$clientH) {
    $dlg.Text = $title
    $dlg.ClientSize = New-Object System.Drawing.Size($clientW, $clientH)
    $dlg.StartPosition = "CenterParent"
    $dlg.FormBorderStyle = "FixedDialog"
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.BackColor = $script:UiCanvas
    $dlg.ForeColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
    $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
    $dlg.KeyPreview = $true
    if ($form -and $form.Icon) {
        try { $dlg.Icon = $form.Icon } catch {}
    }
    $dlg.Add_HandleCreated({
        param($s, $e)
        [RoKMinimalUi.Theme]::EnableDarkTitleBar($s.Handle)
    })
    $dlg.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) {
            $s.Close()
        }
    })
}

function Resolve-OpaqueBackColor($ctrl) {
    $cur = $ctrl
    while ($null -ne $cur) {
        if ($cur.BackColor.A -eq 255) { return $cur.BackColor }
        $cur = $cur.Parent
    }
    return $script:UiCanvas
}

function New-FeatureBanner($parent, [int]$x, [int]$y, [int]$w, [string]$badge, [string]$title, [string]$subtitle, [string]$iconKind, $accentColor, $linkedCheckBox = $null) {
    $hb = New-Object RoKMinimalUi.RoKHeaderBar
    $hb.Location = New-Object System.Drawing.Point($x, $y)
    $hb.Size = New-Object System.Drawing.Size($w, 48)
    $hb.BackColor = (Resolve-OpaqueBackColor $parent)
    $hb.TitleText = $title
    $hb.SubtitleText = $subtitle
    $hb.MasterOnText = (U "\u0110ang b\u1eadt")
    $hb.MasterOffText = (U "\u0110ang t\u1eaft")
    if ($iconKind) {
        $hb.IconImage = [RoKWin32]::GetResourceIcon($iconKind, 22, $false)
    }
    if ($null -ne $linkedCheckBox) {
        $hb.ShowMasterToggle = $true
        $hb.SetMasterCheckedSilent([bool]$linkedCheckBox.Checked)
    } else {
        $hb.ShowMasterToggle = $false
    }
    $parent.Controls.Add($hb)
    return $hb
}

function New-UiSectionHeader($parent, [string]$title, [int]$x, [int]$y, [int]$w, $accentColor = $null) {
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $title
    $lbl.UseMnemonic = $false
    $lbl.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
    $lbl.Font = New-Object System.Drawing.Font("Segoe UI", 8.25, [System.Drawing.FontStyle]::Bold)
    $lbl.Location = New-Object System.Drawing.Point($x, $y)
    $lbl.Size = New-Object System.Drawing.Size($w, 18)
    $parent.Controls.Add($lbl)
    return $lbl
}

function New-UiToggleCard($parent, [int]$x, [int]$y, [int]$w, [int]$h, [string]$title, [string]$subtitle, [string]$iconKind, [bool]$checked, $accentColor = $null, [bool]$isRadio = $false, [bool]$boxed = $false) {
    $row = New-Object RoKMinimalUi.RoKCheckRow
    $row.Location = New-Object System.Drawing.Point($x, $y)
    $row.Size = New-Object System.Drawing.Size($w, $h)
    $row.BackColor = (Resolve-OpaqueBackColor $parent)
    $row.Title = $title
    $row.Subtitle = $subtitle
    $row.IsRadio = $isRadio
    $row.Boxed = $boxed
    if ($accentColor) {
        $row.CheckAccent = $accentColor
    }
    if ($iconKind) {
        $reqIcoSz = if ($h -ge 26) { 22 } else { 18 }
        $row.IconImage = [RoKWin32]::GetResourceIcon($iconKind, $reqIcoSz, $false)
    }
    $row.SetCheckedSilent($checked)
    $parent.Controls.Add($row)
    return $row
}

function New-UiChip($parent, [string]$text, [int]$x, [int]$y, [int]$w, [int]$h, $accentColor = $null) {
    $c = New-Object RoKMinimalUi.RoKChip
    $c.Text = $text
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size($w, $h)
    $c.BackColor = (Resolve-OpaqueBackColor $parent)
    if ($accentColor) {
        $c.AccentColor = $accentColor
    }
    $parent.Controls.Add($c)
    return $c
}

function New-UiStepper($parent, [int]$x, [int]$y, [int]$w, [int]$h, [long]$min, [long]$max, [long]$inc, [long]$val, [string]$suffix, $accentColor = $null, [bool]$thousands = $false) {
    $st = New-Object RoKMinimalUi.RoKNumberInput
    $st.Location = New-Object System.Drawing.Point($x, $y)
    $st.Size = New-Object System.Drawing.Size($w, $h)
    $st.BackColor = (Resolve-OpaqueBackColor $parent)
    $st.Minimum = $min
    $st.Maximum = $max
    $st.Increment = $inc
    $st.Suffix = $suffix
    $st.ThousandsSeparator = $thousands
    $st.Value = $val
    $parent.Controls.Add($st)
    return $st
}

function New-UiDecimalStepper($parent, [int]$x, [int]$y, [int]$w, [int]$h, [double]$min, [double]$max, [double]$inc, [double]$val, [string]$suffix = "M") {
    $st = New-Object RoKMinimalUi.RoKDecimalInput
    $st.Location = New-Object System.Drawing.Point($x, $y)
    $st.Size = New-Object System.Drawing.Size($w, $h)
    $st.BackColor = (Resolve-OpaqueBackColor $parent)
    $st.Minimum = $min
    $st.Maximum = $max
    $st.Increment = $inc
    $st.Suffix = $suffix
    $st.SetValueSilent($val)
    $parent.Controls.Add($st)
    return $st
}

function New-QuietStatusBar($parent, [int]$x, [int]$y, [int]$w) {
    $pnl = New-Object System.Windows.Forms.Panel
    $pnl.Location = New-Object System.Drawing.Point($x, $y)
    $pnl.Size = New-Object System.Drawing.Size($w, 30)
    $pnl.BackColor = $script:UiSurface
    $parent.Controls.Add($pnl)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.UseMnemonic = $false
    $lbl.ForeColor = [System.Drawing.Color]::FromArgb(160, 174, 192)
    $lbl.Font = New-Object System.Drawing.Font("Segoe UI", 8.25)
    $lbl.Location = New-Object System.Drawing.Point(10, 0)
    $lbl.Size = New-Object System.Drawing.Size(($w - 20), 30)
    $lbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pnl.Controls.Add($lbl)
    return $lbl
}

function New-LiveStatusGrid($parent, [int]$x, [int]$y, [int]$w, [int]$h, [array]$colDefs) {
    $wrap = New-Object System.Windows.Forms.Panel
    $wrap.Location = New-Object System.Drawing.Point($x, $y)
    $wrap.Size = New-Object System.Drawing.Size($w, $h)
    $wrap.BackColor = $script:UiBorder
    $wrap.Padding = New-Object System.Windows.Forms.Padding(1)
    $parent.Controls.Add($wrap)

    $g = New-Object System.Windows.Forms.DataGridView
    $g.Dock = "Fill"
    Style-DarkGrid $g $false

    foreach ($cd in $colDefs) {
        $idx = $g.Columns.Add($cd.Name, $cd.Header)
        $col = $g.Columns[$idx]
        $col.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
        if ($cd.Fill) {
            $col.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
        } else {
            $col.Width = [int]$cd.Width
        }
        if ($cd.Align -eq "Center") {
            $col.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
            $col.HeaderCell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
        }
    }

    $wrap.Controls.Add($g)
    return $g
}

function Attach-DialogAutoRefresh($dlg, [scriptblock]$refreshAction, [int]$intervalMs = 2500) {
    $tmr = New-Object System.Windows.Forms.Timer
    $tmr.Interval = $intervalMs
    $tmr.Tag = @{ Dlg = $dlg; Action = $refreshAction }
    $tmr.Add_Tick({
        param($s, $e)
        try {
            $info = $s.Tag
            if ($null -eq $info -or $null -eq $info.Dlg -or $info.Dlg.IsDisposed -or (-not $info.Dlg.Visible)) {
                $s.Stop()
                $s.Dispose()
                return
            }
            if ($null -ne $info.Action) {
                & $info.Action
            }
        } catch {}
    })
    $tmr.Start()
    return $tmr
}

function New-UiSelectBox($parent, [int]$x, [int]$y, [int]$w, [int]$h, [array]$items, [int]$selectedIndex = 0) {
    $sb = New-Object RoKMinimalUi.RoKSelectBox
    $sb.Location = New-Object System.Drawing.Point($x, $y)
    $sb.Size = New-Object System.Drawing.Size($w, $h)
    $sb.BackColor = (Resolve-OpaqueBackColor $parent)
    foreach ($it in $items) {
        [void]$sb.Items.Add([string]$it)
    }
    if ($items.Count -gt 0) {
        $sb.SetSelectedIndexSilent([Math]::Max(0, [Math]::Min($items.Count - 1, $selectedIndex)))
    }
    $parent.Controls.Add($sb)
    return $sb
}

function New-DarkContextMenu([bool]$showImageMargin = $false) {
    $m = New-Object System.Windows.Forms.ContextMenuStrip
    $m.Renderer = New-Object RoKMinimalUi.DarkMenuRenderer
    $m.ShowImageMargin = $showImageMargin
    if ($showImageMargin) {
        $m.ImageScalingSize = New-Object System.Drawing.Size(16, 16)
    }
    $m.BackColor = $script:UiSurface
    $m.ForeColor = $script:UiTextPrimary
    $m.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    return $m
}

$script:ZigpOneShotTimers     = @{}
$script:ZigpUiBgRunspace      = $null
$script:ZigpUiBgJobs          = [hashtable]::Synchronized(@{})
$script:ZigpUiBgQueue         = New-Object System.Collections.Queue
$script:ZigpUiBgActive        = $false

function Stop-ZigpUiBgRunspace {
    try { $script:ZigpUiBgQueue.Clear() } catch {}
    $script:ZigpUiBgActive = $false
    if ($null -ne $script:ZigpUiBgRunspace) {
        try { $script:ZigpUiBgRunspace.Close() } catch {}
        try { $script:ZigpUiBgRunspace.Dispose() } catch {}
        $script:ZigpUiBgRunspace = $null
    }
}

function Stop-AllZigpUiTimers {
    foreach ($tk in @($script:ZigpOneShotTimers.Keys)) {
        try {
            $tm = $script:ZigpOneShotTimers[$tk]
            if ($tm) {
                $tm.Stop()
                $tm.Dispose()
            }
        } catch {}
    }
    $script:ZigpOneShotTimers.Clear()
    Stop-ZigpUiBgRunspace
}

function Schedule-ZigpUiTimerOnce {
    param(
        [string]$Key,
        [int]$DelayMs,
        [scriptblock]$Action,
        [object]$Tag = $null
    )
    if ($null -eq $Action) { return }
    $shouldSync = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
    if ($shouldSync -or $DelayMs -le 0) {
        if ($null -ne $Tag) { & $Action $Tag } else { & $Action }
        return
    }
    $effKey = if ($Key) { $Key } else { ("_oneshot_" + [Guid]::NewGuid().ToString("N")) }
    if ($script:ZigpOneShotTimers.ContainsKey($effKey)) {
        try {
            $oldT = $script:ZigpOneShotTimers[$effKey]
            if ($oldT) {
                $oldT.Stop()
                $oldT.Dispose()
            }
        } catch {}
        [void]$script:ZigpOneShotTimers.Remove($effKey)
    }
    $tmr = New-Object System.Windows.Forms.Timer
    $tmr.Interval = [Math]::Max(15, $DelayMs)
    $tmr.Tag = @{ Key = $effKey; Action = $Action; Arg = $Tag }
    $tmr.Add_Tick({
        param($s, $e)
        $inf = $null
        try {
            $inf = $s.Tag
            if ($s) {
                $s.Stop()
                $s.Dispose()
            }
            if ($inf -and $inf.Key -and $script:ZigpOneShotTimers.ContainsKey($inf.Key)) {
                [void]$script:ZigpOneShotTimers.Remove($inf.Key)
            }
        } catch {}
        if ($inf -and $inf.Action) {
            try {
                if ($null -ne $inf.Arg) { & $inf.Action $inf.Arg } else { & $inf.Action }
            } catch {}
        }
    })
    $script:ZigpOneShotTimers[$effKey] = $tmr
    $tmr.Start()
}

function Sync-SharedAutomationFeatureState {
    if (-not ("RoKAsyncEngine" -as [type])) { return }
    $stSnap = @{
        Fog       = [bool]($chkExploreFogCave -and $chkExploreFogCave.Checked)
        Cave      = [bool]($chkExploreFogCave -and $chkExploreFogCave.Checked)
        Farm      = [bool]($chkAutoFarm -and $chkAutoFarm.Checked)
        Harvest   = [bool]($chkAutoFarm -and $chkAutoFarm.Checked)
        Barb      = [bool]($chkAutoBarb -and $chkAutoBarb.Checked)
        Train     = [bool]($chkAutoTrain -and $chkAutoTrain.Checked)
        Build     = [bool]($chkAutoBuild -and $chkAutoBuild.Checked)
        Research  = [bool]($chkAutoResearch -and $chkAutoResearch.Checked)
        Commander = [bool]($chkAutoCommander -and $chkAutoCommander.Checked)
        Rift      = [bool]($chkAutoRift -and $chkAutoRift.Checked)
        Alliance  = [bool]($chkAutoAlliance -and $chkAutoAlliance.Checked)
        Clan      = [bool]($chkAutoClan -and $chkAutoClan.Checked)
        Market    = [bool]($chkAutoMarket -and $chkAutoMarket.Checked)
        Use       = [bool]($chkAutoUse -and $chkAutoUse.Checked)
        Gift      = [bool]($chkAutoUse -and $chkAutoUse.Checked)
        Event     = [bool]($chkAutoEvent -and $chkAutoEvent.Checked)
        Rotate    = [bool]($chkRotateChars -and $chkRotateChars.Checked)
        CreateAcc = [bool]($chkCreateAccPhone -and $chkCreateAccPhone.Checked)
    }
    [RoKAsyncEngine]::SetSharedState("automation_features", $stSnap)
}

$script:ZigpPendingFeatureSyncOnDone = @{}
$script:ZigpPendingFeatureSyncReq    = @{}
$script:ZigpFeatureSyncGen           = @{}

function Invoke-ZigpFeatureFlagSync {
    param(
        [string]$Feature = "All",
        [bool]$Enabled = $true,
        [scriptblock]$SyncFallback = $null,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null
    )
    $prevGen = if ($script:ZigpFeatureSyncGen.ContainsKey($Feature)) { [int]$script:ZigpFeatureSyncGen[$Feature] } else { 0 }
    $curGen = $prevGen + 1
    $script:ZigpFeatureSyncGen[$Feature] = $curGen

    Sync-SharedAutomationFeatureState
    $shouldSync = (Test-Path function:Test-ZigpShouldRunSync) -and (Test-ZigpShouldRunSync)
    if ($shouldSync) {
        if ($null -ne $SyncFallback) {
            & $SyncFallback $Enabled
        } elseif (Test-Path function:Sync-BoxFeatureFlags) {
            [void](Sync-BoxFeatureFlags -Feature $Feature -Enabled $Enabled)
        }
        if ($null -ne $OnComplete) { & $OnComplete }
        return
    }
    if (Test-Path function:Sync-BoxFeatureFlags) {
        $uiCtrl = if ($null -ne $Control) { $Control } else { $form }
        $script:ZigpPendingFeatureSyncReq[$Feature] = @{
            Feature    = $Feature
            Enabled    = $Enabled
            Gen        = $curGen
            OnComplete = $OnComplete
            Control    = $uiCtrl
        }
        Schedule-ZigpUiTimerOnce ("feat_sync_" + $Feature) 15 {
            param($fKey)
            $req = $null
            if ($script:ZigpPendingFeatureSyncReq.ContainsKey($fKey)) {
                $req = $script:ZigpPendingFeatureSyncReq[$fKey]
                [void]$script:ZigpPendingFeatureSyncReq.Remove($fKey)
            }
            if (-not $req) { return }
            $latestGen = if ($script:ZigpFeatureSyncGen.ContainsKey($req.Feature)) { [int]$script:ZigpFeatureSyncGen[$req.Feature] } else { 0 }
            if ([int]$req.Gen -ne $latestGen) { return }
            $cb = $null
            if ($null -ne $req.OnComplete) {
                $script:ZigpPendingFeatureSyncOnDone[$req.Feature] = @{
                    Fn  = $req.OnComplete
                    Gen = [int]$req.Gen
                }
                $cb = {
                    param($res)
                    $fName = if ($res -and $res.Feature) { [string]$res.Feature } else { "" }
                    if ($fName -and $script:ZigpPendingFeatureSyncOnDone.ContainsKey($fName)) {
                        $cbInf = $script:ZigpPendingFeatureSyncOnDone[$fName]
                        [void]$script:ZigpPendingFeatureSyncOnDone.Remove($fName)
                        $curNowGen = if ($script:ZigpFeatureSyncGen.ContainsKey($fName)) { [int]$script:ZigpFeatureSyncGen[$fName] } else { 0 }
                        if ($cbInf -and $cbInf.Fn -and ([int]$cbInf.Gen -eq $curNowGen)) {
                            & $cbInf.Fn
                        }
                    }
                }
            }
            [void](Sync-BoxFeatureFlags -Feature $req.Feature -Enabled ([bool]$req.Enabled) -Async -Control $req.Control -OnComplete $cb)
        } $Feature
        return
    }
    if ($null -ne $SyncFallback) { & $SyncFallback $Enabled }
    if ($null -ne $OnComplete) { & $OnComplete }
}

function Start-ZigpUiBgNext {
    if ($script:ZigpUiBgActive -or $script:ZigpUiBgQueue.Count -eq 0) { return }
    $job = $script:ZigpUiBgQueue.Dequeue()
    if (-not $job) { return }
    $script:ZigpUiBgActive = $true
    $jobId = [string]$job.Id
    try {
        if ($null -eq $script:ZigpUiBgRunspace -or
            $script:ZigpUiBgRunspace.RunspaceStateInfo.State -ne [System.Management.Automation.Runspaces.RunspaceState]::Opened) {
            $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
            $rs.ApartmentState = [System.Threading.ApartmentState]::MTA
            $rs.ThreadOptions  = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
            $rs.Open()
            $script:ZigpUiBgRunspace = $rs
        }
        $ps = [System.Management.Automation.PowerShell]::Create()
        $ps.Runspace = $script:ZigpUiBgRunspace
        [void]$ps.AddScript({
            param($jobRecord, $scriptBody, $argVal, $ctxEnv, $uiCtrl, $uiDoneAction)
            $outWrap = @{ Ok = $false; Result = $null; Error = "" }
            try {
                if ((-not $global:__ZigpBgLoaded) -and $ctxEnv.AppSrcRoot) {
                    $env:ZIGP_TEST_MODE = $ctxEnv.TestMode
                    $Global:ToolRoot = $ctxEnv.ToolRoot
                    foreach ($relM in @(
                        "Core\01_Config.ps1",
                        "Core\02_Win32Native.ps1",
                        "Engine\01_SaveParser.ps1",
                        "Engine\02_BoxFlagSync.ps1",
                        "Engine\03_ProxyEngine.ps1",
                        "Engine\04_SandboxManager.ps1",
                        "Engine\05_SystemOptimizer.ps1",
                        "Engine\06_AutoUpdater.ps1",
                        "Bots\01_TelemetryState.ps1"
                    )) {
                        $mp = Join-Path $ctxEnv.AppSrcRoot $relM
                        if (Test-Path -LiteralPath $mp) { . $mp }
                    }
                    $global:__ZigpBgLoaded = $true
                }
                $env:ZIGP_TEST_MODE                = $ctxEnv.TestMode
                $Global:ToolRoot                   = $ctxEnv.ToolRoot
                $ToolRoot                          = $ctxEnv.ToolRoot
                $AccountsRoot                      = $ctxEnv.AccountsRoot
                $ConfigRoot                        = $ctxEnv.ConfigRoot
                $LogsRoot                          = $ctxEnv.LogsRoot
                $MetaFile                          = $ctxEnv.MetaFile
                $script:SandboxieIniPath           = $ctxEnv.SandboxieIniPath
                $Global:VnGameDir                  = $ctxEnv.VnGameDir
                $Global:IntlGameDir                = $ctxEnv.IntlGameDir
                $BaseGameDir                       = $ctxEnv.BaseGameDir
                $script:EnableProxyLogicInTestMode = [bool]$ctxEnv.EnableProxyTest
                if ($ctxEnv.UpdateConfig -and $script:UpdateConfig) {
                    foreach ($uk in @($ctxEnv.UpdateConfig.Keys)) { $script:UpdateConfig[$uk] = $ctxEnv.UpdateConfig[$uk] }
                }
                if ($ctxEnv.SysOptConfig -and $script:SysOptConfig) {
                    foreach ($sk in @($ctxEnv.SysOptConfig.Keys)) { $script:SysOptConfig[$sk] = $ctxEnv.SysOptConfig[$sk] }
                }
                if ($ctxEnv.CreateAccConfig -and $script:CreateAccountConfig) {
                    foreach ($ck in @($ctxEnv.CreateAccConfig.Keys)) { $script:CreateAccountConfig[$ck] = $ctxEnv.CreateAccConfig[$ck] }
                }
                $script:AccountMetaCache = $null
                $sbExec = [scriptblock]::Create($scriptBody)
                $val = & $sbExec $argVal $ctxEnv
                $outWrap.Ok = $true
                $outWrap.Result = $val
            } catch {
                $outWrap.Ok = $false
                $outWrap.Error = if ($_.Exception -and $_.Exception.Message) { [string]$_.Exception.Message } else { "Background error" }
            } finally {
                $jobRecord["Outcome"] = $outWrap
                try {
                    if ($null -ne $uiDoneAction) {
                        [RoKAsyncEngine]::PostToUi($uiCtrl, $uiDoneAction)
                    }
                } catch {}
            }
        }).AddArgument($job).AddArgument($job.ScriptBody).AddArgument($job.Arg).AddArgument($job.CtxEnv).AddArgument($job.Control).AddArgument($job.UiDoneAction)
        $job["PowerShell"] = $ps
        $job["AsyncResult"] = $ps.BeginInvoke()
    } catch {
        $script:ZigpUiBgActive = $false
        $job["Outcome"] = @{ Ok = $false; Result = $null; Error = $_.Exception.Message }
        Complete-ZigpUiBgJob $jobId
    }
}

function Complete-ZigpUiBgJob([string]$jobId) {
    $job = $null
    if ($jobId -and $script:ZigpUiBgJobs.ContainsKey($jobId)) {
        $job = $script:ZigpUiBgJobs[$jobId]
        [void]$script:ZigpUiBgJobs.Remove($jobId)
    }
    if ($job) {
        if ($job.PowerShell) {
            try {
                if ($job.AsyncResult) { [void]$job.PowerShell.EndInvoke($job.AsyncResult) }
            } catch {}
            try { $job.PowerShell.Dispose() } catch {}
        }
    }
    $script:ZigpUiBgActive = $false
    Start-ZigpUiBgNext
    if ($job -and $job.OnComplete) {
        try { & $job.OnComplete $job.Outcome } catch {}
    }
}

function Start-ZigpUiBackgroundPsWork {
    param(
        [string]$TaskKey = "",
        [string]$ScriptBody,
        [object]$Argument = $null,
        [scriptblock]$OnComplete = $null,
        [System.Windows.Forms.Control]$Control = $null,
        [switch]$ReplacePending
    )
    if (-not $ScriptBody) { return }
    $ctxEnv = @{
        AppSrcRoot       = $script:ZigpSrcRootDir
        ToolRoot         = $ToolRoot
        AccountsRoot     = $AccountsRoot
        ConfigRoot       = $ConfigRoot
        LogsRoot         = $LogsRoot
        MetaFile         = $MetaFile
        SandboxieIniPath = $script:SandboxieIniPath
        VnGameDir        = $Global:VnGameDir
        IntlGameDir      = $Global:IntlGameDir
        BaseGameDir      = $BaseGameDir
        TestMode         = $env:ZIGP_TEST_MODE
        EnableProxyTest  = [bool]$script:EnableProxyLogicInTestMode
        UpdateConfig     = if ($script:UpdateConfig) { $script:UpdateConfig.Clone() } else { @{} }
        SysOptConfig     = if ($script:SysOptConfig) { $script:SysOptConfig.Clone() } else { @{} }
        CreateAccConfig  = if ($script:CreateAccountConfig) { $script:CreateAccountConfig.Clone() } else { @{} }
        RotateChecked    = [bool]($chkRotateChars -and $chkRotateChars.Checked)
    }
    if ($ReplacePending -and $TaskKey -and $script:ZigpUiBgQueue.Count -gt 0) {
        $kept = New-Object System.Collections.Queue
        while ($script:ZigpUiBgQueue.Count -gt 0) {
            $qi = $script:ZigpUiBgQueue.Dequeue()
            if ($qi -and $qi.TaskKey -eq $TaskKey) {
                [void]$script:ZigpUiBgJobs.Remove($qi.Id)
            } else {
                $kept.Enqueue($qi)
            }
        }
        $script:ZigpUiBgQueue = $kept
    }
    $jobId = "uibg_" + [Guid]::NewGuid().ToString("N")
    $uiAct = [System.Action]([scriptblock]::Create("Complete-ZigpUiBgJob '$jobId'"))
    $effCtrl = if ($null -ne $Control) { $Control } else { $form }
    $job = [hashtable]::Synchronized(@{
        Id           = $jobId
        TaskKey      = $TaskKey
        ScriptBody   = $ScriptBody
        Arg          = $Argument
        CtxEnv       = $ctxEnv
        OnComplete   = $OnComplete
        Control      = $effCtrl
        UiDoneAction = $uiAct
        Outcome      = $null
        PowerShell   = $null
        AsyncResult  = $null
    })
    $script:ZigpUiBgJobs[$jobId] = $job
    $script:ZigpUiBgQueue.Enqueue($job)
    Start-ZigpUiBgNext
}
