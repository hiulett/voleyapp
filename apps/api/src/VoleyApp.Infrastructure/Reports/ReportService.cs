using System.Globalization;
using System.Text;
using ClosedXML.Excel;

namespace VoleyApp.Infrastructure.Reports;

/// <summary>Generador PDF mínimo (PDF 1.4, Helvetica, WinAnsiEncoding) para reportes tabulares simples, sin dependencias externas.</summary>
public static class SimplePdfWriter
{
    public static byte[] Build(string title, IEnumerable<string> lines)
    {
        var all = new List<string> { title };
        all.AddRange(lines);

        var pages = new List<List<string>>();
        for (var i = 0; i < all.Count; i += 46)
        {
            pages.Add(all.Skip(i).Take(46).ToList());
        }

        if (pages.Count == 0)
        {
            pages.Add([title]);
        }

        var pageIds = new List<int>();
        var contents = new List<(int PageId, int ContentId, string Content)>();
        var nextId = 4;
        foreach (var page in pages)
        {
            pageIds.Add(nextId);
            contents.Add((nextId, nextId + 1, BuildContent(page)));
            nextId += 2;
        }

        var parts = new List<string>
        {
            $"{1} 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
            $"2 0 obj\n<< /Type /Pages /Kids [{string.Join(" ", pageIds.Select(id => $"{id} 0 R"))}] /Count {pageIds.Count} >>\nendobj\n",
            "3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>\nendobj\n"
        };

        foreach (var (pageId, contentId, content) in contents)
        {
            parts.Add($"{pageId} 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents {contentId} 0 R >>\nendobj\n");
            var length = Encoding.Latin1.GetByteCount(content);
            parts.Add($"{contentId} 0 obj\n<< /Length {length} >>\nstream\n{content}\nendstream\nendobj\n");
        }

        using var ms = new MemoryStream();
        void Write(string text)
        {
            var bytes = Encoding.Latin1.GetBytes(text);
            ms.Write(bytes, 0, bytes.Length);
        }

        Write("%PDF-1.4\n");
        var offsets = new List<int>();
        foreach (var part in parts)
        {
            offsets.Add((int)ms.Position);
            Write(part);
        }

        var xrefPosition = (int)ms.Position;
        Write($"xref\n0 {offsets.Count + 1}\n0000000000 65535 f \n");
        foreach (var offset in offsets)
        {
            Write($"{offset:0000000000} 00000 n \n");
        }

        Write($"trailer\n<< /Size {offsets.Count + 1} /Root 1 0 R >>\nstartxref\n{xrefPosition}\n%%EOF");
        return ms.ToArray();
    }

    private static string BuildContent(List<string> lines)
    {
        var sb = new StringBuilder();
        sb.Append("BT\n");
        var y = 760;
        for (var i = 0; i < lines.Count; i++)
        {
            var size = i == 0 ? 14 : 9;
            sb.Append('/').Append("F1 ").Append(size).Append(" Tf\n1 0 0 1 36 ").Append(y).Append(" Tm\n(").Append(Escape(lines[i])).Append(") Tj\n");
            y -= i == 0 ? 22 : 14;
        }

        sb.Append("ET");
        return sb.ToString();
    }

    private static string Escape(string text)
    {
        var sb = new StringBuilder(text.Length);
        foreach (var ch in text)
        {
            switch (ch)
            {
                case '(':
                    sb.Append("\\(");
                    break;
                case ')':
                    sb.Append("\\)");
                    break;
                case '\\':
                    sb.Append("\\\\");
                    break;
                case '\r':
                    break;
                case '\n':
                    sb.Append(' ');
                    break;
                default:
                    sb.Append(ch <= 255 ? ch : '?');
                    break;
            }
        }

        return sb.ToString();
    }
}

public static class ReportService
{
    public sealed record Sheet(string Name, string[] Headers, IEnumerable<object?[]> Rows);

    public static byte[] Xlsx(IEnumerable<Sheet> sheets)
    {
        using var workbook = new XLWorkbook();
        foreach (var sheet in sheets)
        {
            var ws = workbook.Worksheets.Add(sheet.Name);
            for (var c = 0; c < sheet.Headers.Length; c++)
            {
                ws.Cell(1, c + 1).Value = sheet.Headers[c];
                ws.Cell(1, c + 1).Style.Font.Bold = true;
            }

            var rowIndex = 2;
            foreach (var row in sheet.Rows)
            {
                for (var c = 0; c < row.Length; c++)
                {
                    var value = row[c];
                    if (value is null)
                    {
                        ws.Cell(rowIndex, c + 1).Value = string.Empty;
                    }
                    else if (value is decimal d)
                    {
                        ws.Cell(rowIndex, c + 1).Value = d;
                    }
                    else if (value is int i)
                    {
                        ws.Cell(rowIndex, c + 1).Value = i;
                    }
                    else
                    {
                        ws.Cell(rowIndex, c + 1).Value = Convert.ToString(value, CultureInfo.InvariantCulture) ?? string.Empty;
                    }
                }

                rowIndex++;
            }

            if (sheet.Headers.Length > 0)
            {
                ws.Columns(1, sheet.Headers.Length).AdjustToContents();
            }
        }

        using var ms = new MemoryStream();
        workbook.SaveAs(ms);
        return ms.ToArray();
    }
}
