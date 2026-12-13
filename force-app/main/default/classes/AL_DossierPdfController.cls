/**
 * @description Controller for AL_DossierPdf: renders the same Markdown as HTML, as a PDF.
 */
public with sharing class AL_DossierPdfController {
    /** @description Dossier body as HTML. */
    public String html { get; private set; }
    /** @description Page title. */
    public String title { get; private set; }

    /**
     * @description Builds the dossier for the scanId page parameter.
     */
    public AL_DossierPdfController() {
        String scanIdParameter = ApexPages.currentPage().getParameters().get('scanId');
        title = 'Automation dossier';
        try {
            Id scanId = Id.valueOf(scanIdParameter);
            html = AL_Markdown.toHtml(AL_DossierController.buildMarkdown(scanId));
            AL_WorkbenchController.ScanRow scan = AL_WorkbenchController.getScan(scanId);
            title = 'Automation dossier - ' + scan.objectApiName;
            ApexPages.currentPage()
                .getHeaders()
                .put('content-disposition', 'inline; filename=AutomationLens_' + scan.objectApiName + '_' + scan.name + '.pdf');
        } catch (Exception buildException) {
            html = '<p>Could not build the dossier: ' + buildException.getMessage().escapeHtml4() + '</p>';
        }
    }
}
