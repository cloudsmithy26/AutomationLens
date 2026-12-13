/** Controller for AL_DossierPdf: renders the same Markdown as HTML, as a PDF. */
public with sharing class AL_DossierPdfController {
    public String html { get; private set; }
    public String title { get; private set; }

    public AL_DossierPdfController() {
        String scanId = ApexPages.currentPage().getParameters().get('scanId');
        title = 'Automation dossier';
        try {
            Id sid = Id.valueOf(scanId);
            html = AL_Markdown.toHtml(AL_DossierController.buildMarkdown(sid));
            AL_WorkbenchController.ScanRow scan = AL_WorkbenchController.getScan(sid);
            title = 'Automation dossier - ' + scan.objectApiName;
            ApexPages.currentPage()
                .getHeaders()
                .put('content-disposition', 'inline; filename=AutomationLens_' + scan.objectApiName + '_' + scan.name + '.pdf');
        } catch (Exception e) {
            html = '<p>Could not build the dossier: ' + e.getMessage().escapeHtml4() + '</p>';
        }
    }
}
