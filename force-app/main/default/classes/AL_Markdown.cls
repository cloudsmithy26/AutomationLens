/** Minimal Markdown to HTML for the dossier: headings, lists, tables, paragraphs, bold and code. Input is escaped first. */
public with sharing class AL_Markdown {
    public static String toHtml(String markdown) {
        if (markdown == null) {
            return '';
        }
        List<String> out = new List<String>();
        List<String> lines = markdown.split('\n');
        Boolean inList = false;
        Boolean inTable = false;
        Boolean headerDone = false;
        for (String raw : lines) {
            String line = raw.trim();
            Boolean isTable = line.startsWith('|') && line.endsWith('|');
            Boolean isItem = line.startsWith('- ');
            if (inList && !isItem) {
                out.add('</ul>');
                inList = false;
            }
            if (inTable && !isTable) {
                out.add('</tbody></table>');
                inTable = false;
            }
            if (String.isBlank(line)) {
                continue;
            }
            if (isTable) {
                List<String> cells = splitRow(line);
                if (!inTable) {
                    out.add('<table><thead><tr>');
                    for (String c : cells) {
                        out.add('<th>' + inline(c) + '</th>');
                    }
                    out.add('</tr></thead><tbody>');
                    inTable = true;
                    headerDone = false;
                    continue;
                }
                if (!headerDone && line.replaceAll('[|\\-\\s:]', '') == '') {
                    headerDone = true;
                    continue;
                }
                out.add('<tr>');
                for (String c : cells) {
                    out.add('<td>' + inline(c) + '</td>');
                }
                out.add('</tr>');
            } else if (isItem) {
                if (!inList) {
                    out.add('<ul>');
                    inList = true;
                }
                out.add('<li>' + inline(line.substring(2)) + '</li>');
            } else if (line.startsWith('### ')) {
                out.add('<h3>' + inline(line.substring(4)) + '</h3>');
            } else if (line.startsWith('## ')) {
                out.add('<h2>' + inline(line.substring(3)) + '</h2>');
            } else if (line.startsWith('# ')) {
                out.add('<h1>' + inline(line.substring(2)) + '</h1>');
            } else {
                out.add('<p>' + inline(line) + '</p>');
            }
        }
        if (inList) {
            out.add('</ul>');
        }
        if (inTable) {
            out.add('</tbody></table>');
        }
        return String.join(out, '\n');
    }

    private static List<String> splitRow(String line) {
        String placeholder = '~~PIPE~~';
        String rowText = line.substring(1, line.length() - 1).replace('\\|', placeholder);
        List<String> cells = new List<String>();
        for (String c : rowText.split('\\|', -1)) {
            cells.add(c.replace(placeholder, '|').trim());
        }
        return cells;
    }

    private static String inline(String text) {
        String s = text.escapeHtml4();
        s = s.replaceAll('\\*\\*(.+?)\\*\\*', '<strong>$1</strong>');
        s = s.replaceAll('`([^`]+)`', '<code>$1</code>');
        return s;
    }
}
