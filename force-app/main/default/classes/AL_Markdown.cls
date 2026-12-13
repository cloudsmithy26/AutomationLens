/**
 * @description Minimal Markdown to HTML for the dossier: headings, lists, tables, paragraphs, bold and code.
 * Input is escaped first.
 */
public with sharing class AL_Markdown {
    /**
     * @description Converts dossier Markdown to HTML.
     * @param markdown the Markdown
     * @return escaped HTML
     */
    public static String toHtml(String markdown) {
        if (markdown == null) {
            return '';
        }
        List<String> listHtml = new List<String>();
        Boolean isInList = false;
        Boolean isInTable = false;
        Boolean isHeaderDone = false;
        for (String rawLine : markdown.split('\n')) {
            String line = rawLine.trim();
            Boolean isTableRow = line.startsWith('|') && line.endsWith('|');
            Boolean isListItem = line.startsWith('- ');
            if (isInList && !isListItem) {
                listHtml.add('</ul>');
                isInList = false;
            }
            if (isInTable && !isTableRow) {
                listHtml.add('</tbody></table>');
                isInTable = false;
            }
            if (String.isBlank(line)) {
                continue;
            }
            if (isTableRow) {
                List<String> listCells = splitRow(line);
                if (!isInTable) {
                    listHtml.add('<table><thead><tr>');
                    for (String cell : listCells) {
                        listHtml.add('<th>' + inline(cell) + '</th>');
                    }
                    listHtml.add('</tr></thead><tbody>');
                    isInTable = true;
                    isHeaderDone = false;
                    continue;
                }
                if (!isHeaderDone && line.replaceAll('[|\\-\\s:]', '') == '') {
                    isHeaderDone = true;
                    continue;
                }
                listHtml.add('<tr>');
                for (String cell : listCells) {
                    listHtml.add('<td>' + inline(cell) + '</td>');
                }
                listHtml.add('</tr>');
            } else if (isListItem) {
                if (!isInList) {
                    listHtml.add('<ul>');
                    isInList = true;
                }
                listHtml.add('<li>' + inline(line.substring(2)) + '</li>');
            } else if (line.startsWith('### ')) {
                listHtml.add('<h3>' + inline(line.substring(4)) + '</h3>');
            } else if (line.startsWith('## ')) {
                listHtml.add('<h2>' + inline(line.substring(3)) + '</h2>');
            } else if (line.startsWith('# ')) {
                listHtml.add('<h1>' + inline(line.substring(2)) + '</h1>');
            } else {
                listHtml.add('<p>' + inline(line) + '</p>');
            }
        }
        if (isInList) {
            listHtml.add('</ul>');
        }
        if (isInTable) {
            listHtml.add('</tbody></table>');
        }
        return String.join(listHtml, '\n');
    }

    private static List<String> splitRow(String line) {
        String placeholder = '~~PIPE~~';
        String rowText = line.substring(1, line.length() - 1).replace('\\|', placeholder);
        List<String> listCells = new List<String>();
        for (String cell : rowText.split('\\|', -1)) {
            listCells.add(cell.replace(placeholder, '|').trim());
        }
        return listCells;
    }

    private static String inline(String text) {
        String html = text.escapeHtml4();
        html = html.replaceAll('\\*\\*(.+?)\\*\\*', '<strong>$1</strong>');
        html = html.replaceAll('`([^`]+)`', '<code>$1</code>');
        return html;
    }
}
