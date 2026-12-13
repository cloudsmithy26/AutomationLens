/**
 * Backs the AutomationLens Setup tab.
 *
 * The External Credential (AL_Self_EC) and Named Credential (AL_Self) ship with the package
 * pointing at login.salesforce.com. This class points them at this org and saves the
 * External Client App's consumer key and secret on the Admin principal, so creating that
 * app is the only manual step.
 *
 * Each write is its own @AuraEnabled call: ConnectApi allows one credential write per
 * transaction, and a callout cannot follow a write in the same transaction.
 */
public with sharing class AL_SetupController {

    @TestVisible
    private static final String PRINCIPAL = 'Admin';
    @TestVisible
    private static final String DEFAULT_EXTERNAL_CREDENTIAL = 'AL_Self_EC';
    @TestVisible
    private static Gateway gateway = new Gateway();

    public class SetupState {
        @AuraEnabled public String orgUrl;
        @AuraEnabled public String tokenEndpoint;
        @AuraEnabled public String callbackUrl;
        @AuraEnabled public String namedCredential;
        @AuraEnabled public String externalCredential;
        @AuraEnabled public Boolean found = false;
        @AuraEnabled public Boolean urlReady = false;
        @AuraEnabled public Boolean tokenReady = false;
        @AuraEnabled public Boolean secretSaved = false;
        @AuraEnabled public String message;
    }

    public class StepResult {
        @AuraEnabled public Boolean ok;
        @AuraEnabled public Boolean changed = false;
        @AuraEnabled public String detail;
        @AuraEnabled public String advice;

        StepResult(Boolean ok, String detail, String advice) {
            this.ok = ok;
            this.detail = detail;
            this.advice = advice;
        }
    }

    @AuraEnabled
    public static SetupState getState() {
        SetupState state = new SetupState();
        state.orgUrl = AL_Util.baseUrl();
        state.tokenEndpoint = state.orgUrl + '/services/oauth2/token';
        state.callbackUrl = state.orgUrl + '/services/authcallback/AutomationLens';
        state.namedCredential = AL_Settings.namedCredential();
        state.externalCredential = DEFAULT_EXTERNAL_CREDENTIAL;
        try {
            state.externalCredential = externalCredentialName(state.namedCredential);
            state.found = true;
            state.urlReady = sameUrl(gateway.namedCredentialUrl(state.namedCredential), state.orgUrl);
            state.tokenReady = sameUrl(gateway.tokenUrl(state.externalCredential), state.tokenEndpoint);
            state.secretSaved = gateway.hasSecret(state.externalCredential, PRINCIPAL);
        } catch (Exception e) {
            state.message = e.getMessage();
        }
        return state;
    }

    /** Step A: Named Credential URL = this org's My Domain URL. */
    @AuraEnabled
    public static StepResult setNamedCredentialUrl() {
        String namedCredential = AL_Settings.namedCredential();
        String orgUrl = AL_Util.baseUrl();
        try {
            if (sameUrl(gateway.namedCredentialUrl(namedCredential), orgUrl)) {
                return new StepResult(true, 'Named Credential already points to ' + orgUrl + '.', null);
            }
            gateway.updateNamedCredentialUrl(namedCredential, orgUrl);
            StepResult result = new StepResult(true, 'Named Credential now points to ' + orgUrl + '.', null);
            result.changed = true;
            return result;
        } catch (Exception e) {
            return writeFailed(e);
        }
    }

    /** Step B: External Credential token endpoint = this org's OAuth token URL. */
    @AuraEnabled
    public static StepResult setTokenEndpoint() {
        String tokenEndpoint = AL_Util.baseUrl() + '/services/oauth2/token';
        try {
            String externalCredential = externalCredentialName(AL_Settings.namedCredential());
            if (sameUrl(gateway.tokenUrl(externalCredential), tokenEndpoint)) {
                return new StepResult(true, 'Token endpoint already set.', null);
            }
            gateway.updateTokenUrl(externalCredential, tokenEndpoint);
            StepResult result = new StepResult(true, 'Token endpoint set to ' + tokenEndpoint + '.', null);
            result.changed = true;
            return result;
        } catch (Exception e) {
            return writeFailed(e);
        }
    }

    /** Step C: save the External Client App's consumer key and secret on the Admin principal. */
    @AuraEnabled
    public static StepResult saveClientCredentials(String clientId, String clientSecret) {
        if (String.isBlank(clientId) || String.isBlank(clientSecret)) {
            return new StepResult(false, 'Consumer key and consumer secret are both required.',
                'Copy them from the External Client App: Settings > OAuth Settings > Consumer Key and Secret.');
        }
        try {
            String externalCredential = externalCredentialName(AL_Settings.namedCredential());
            gateway.saveSecret(externalCredential, PRINCIPAL, clientId.trim(), clientSecret.trim(),
                gateway.hasSecret(externalCredential, PRINCIPAL));
            StepResult result = new StepResult(true, 'Consumer key and secret saved.', null);
            result.changed = true;
            return result;
        } catch (Exception e) {
            return writeFailed(e);
        }
    }

    /** Step D: one Tooling API query through the Named Credential, with a diagnosis on failure. */
    @AuraEnabled
    public static StepResult testConnection() {
        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:' + AL_Settings.namedCredential() + '/services/data/v' + AL_Settings.apiVersion()
            + '/tooling/query/?q=' + EncodingUtil.urlEncode('SELECT Id FROM ApexClass LIMIT 1', 'UTF-8'));
        request.setMethod('GET');
        request.setHeader('Accept', 'application/json');
        request.setTimeout(60000);
        HttpResponse response;
        try {
            response = new Http().send(request);
        } catch (Exception e) {
            return diagnoseException(e.getMessage());
        }
        return diagnoseStatus(response.getStatusCode(), response.getStatus(), response.getHeader('Location'));
    }

    @TestVisible
    private static StepResult diagnoseException(String message) {
        String text = message == null ? '' : message;
        String advice;
        if (text.containsIgnoreCase('no client credentials user')) {
            advice = 'The External Client App has no Run As user. Open the app > Policies > Edit, enable '
                + 'Client Credentials Flow and set Run As to an admin user.';
        } else if (text.containsIgnoreCase('invalid_client')) {
            advice = 'Salesforce does not know this consumer key yet. New apps take 2-10 minutes to become '
                + 'active; wait and test again. If it persists, paste the key and secret again.';
        } else if (text.containsIgnoreCase('credential')) {
            advice = 'The key and secret are missing, or your permission set has no access to the '
                + 'AL_Self_EC Admin principal. Save the key and secret again and check the permission set.';
        } else {
            advice = 'The callout did not reach Salesforce. Run the setup steps again.';
        }
        return new StepResult(false, text, advice);
    }

    @TestVisible
    private static StepResult diagnoseStatus(Integer statusCode, String status, String location) {
        if (statusCode == 200) {
            return new StepResult(true, 'HTTP 200', 'Connected. AutomationLens is ready to scan.');
        }
        if (statusCode == 301 || statusCode == 302) {
            return new StepResult(false, 'HTTP ' + statusCode + ' redirect to ' + location,
                'The Named Credential URL is not this org\'s My Domain URL. Run the setup steps again.');
        }
        if (statusCode == 401) {
            return new StepResult(false, 'HTTP 401',
                'Login rejected. Check the consumer key and secret, and that Client Credentials Flow is enabled '
                + 'on the External Client App (Settings and Policies).');
        }
        if (statusCode == 403) {
            return new StepResult(false, 'HTTP 403',
                'Logged in, but the Run As user cannot use the API. Give it API Enabled and View Setup and Configuration.');
        }
        return new StepResult(false, 'HTTP ' + statusCode + ' ' + status, 'Unexpected response from the Tooling API.');
    }

    private static StepResult writeFailed(Exception e) {
        return new StepResult(false, e.getMessage(),
            'Run setup as a System Administrator (Customize Application and Manage Named Credentials).');
    }

    private static String externalCredentialName(String namedCredential) {
        String name = gateway.externalCredentialName(namedCredential);
        return String.isBlank(name) ? DEFAULT_EXTERNAL_CREDENTIAL : name;
    }

    private static Boolean sameUrl(String left, String right) {
        return String.isNotBlank(left) && String.isNotBlank(right)
            && left.removeEnd('/').equalsIgnoreCase(right.removeEnd('/'));
    }

    /** Thin wrapper over ConnectApi.NamedCredentials so tests can replace it. */
    public virtual class Gateway {
        public virtual String namedCredentialUrl(String namedCredential) {
            return ConnectApi.NamedCredentials.getNamedCredential(namedCredential).calloutUrl;
        }

        public virtual String externalCredentialName(String namedCredential) {
            List<ConnectApi.ExternalCredential> linked =
                ConnectApi.NamedCredentials.getNamedCredential(namedCredential).externalCredentials;
            return linked == null || linked.isEmpty() ? null : linked[0].developerName;
        }

        public virtual void updateNamedCredentialUrl(String namedCredential, String url) {
            ConnectApi.NamedCredential current = ConnectApi.NamedCredentials.getNamedCredential(namedCredential);
            ConnectApi.NamedCredentialInput input = new ConnectApi.NamedCredentialInput();
            input.developerName = current.developerName;
            input.masterLabel = current.masterLabel;
            input.type = current.type;
            input.calloutUrl = url;
            input.externalCredentials = new List<ConnectApi.ExternalCredentialInput>();
            for (ConnectApi.ExternalCredential linked : current.externalCredentials) {
                ConnectApi.ExternalCredentialInput reference = new ConnectApi.ExternalCredentialInput();
                reference.developerName = linked.developerName;
                input.externalCredentials.add(reference);
            }
            ConnectApi.NamedCredentialCalloutOptionsInput options = new ConnectApi.NamedCredentialCalloutOptionsInput();
            options.generateAuthorizationHeader = current.calloutOptions.generateAuthorizationHeader;
            options.allowMergeFieldsInHeader = current.calloutOptions.allowMergeFieldsInHeader;
            options.allowMergeFieldsInBody = current.calloutOptions.allowMergeFieldsInBody;
            input.calloutOptions = options;
            ConnectApi.NamedCredentials.updateNamedCredential(namedCredential, input);
        }

        public virtual String tokenUrl(String externalCredential) {
            for (ConnectApi.ExternalCredentialParameter parameter :
                    ConnectApi.NamedCredentials.getExternalCredential(externalCredential).parameters) {
                if (parameter.parameterType == ConnectApi.ExternalCredentialParameterType.AuthProviderUrl) {
                    return parameter.parameterValue;
                }
            }
            return null;
        }

        public virtual void updateTokenUrl(String externalCredential, String url) {
            ConnectApi.ExternalCredential current = ConnectApi.NamedCredentials.getExternalCredential(externalCredential);
            ConnectApi.ExternalCredentialInput input = new ConnectApi.ExternalCredentialInput();
            input.developerName = current.developerName;
            input.masterLabel = current.masterLabel;
            input.authenticationProtocol = current.authenticationProtocol;
            input.authenticationProtocolVariant = current.authenticationProtocolVariant;
            input.parameters = new List<ConnectApi.ExternalCredentialParameterInput>();
            for (ConnectApi.ExternalCredentialParameter parameter : current.parameters) {
                ConnectApi.ExternalCredentialParameterInput copy = new ConnectApi.ExternalCredentialParameterInput();
                copy.parameterName = parameter.parameterName;
                copy.parameterType = parameter.parameterType;
                copy.parameterValue = parameter.parameterType == ConnectApi.ExternalCredentialParameterType.AuthProviderUrl
                    ? url : parameter.parameterValue;
                input.parameters.add(copy);
            }
            // Principal access from permission sets is kept by the update.
            input.principals = new List<ConnectApi.ExternalCredentialPrincipalInput>();
            for (ConnectApi.ExternalCredentialPrincipal principal : current.principals) {
                ConnectApi.ExternalCredentialPrincipalInput copy = new ConnectApi.ExternalCredentialPrincipalInput();
                copy.principalName = principal.principalName;
                copy.principalType = principal.principalType;
                copy.sequenceNumber = principal.sequenceNumber;
                input.principals.add(copy);
            }
            ConnectApi.NamedCredentials.updateExternalCredential(externalCredential, input);
        }

        public virtual Boolean hasSecret(String externalCredential, String principal) {
            ConnectApi.Credential credential = ConnectApi.NamedCredentials.getCredential(
                externalCredential, principal, ConnectApi.CredentialPrincipalType.NamedPrincipal);
            return credential != null && credential.credentials != null && credential.credentials.containsKey('clientId');
        }

        public virtual void saveSecret(String externalCredential, String principal, String clientId, String clientSecret,
                Boolean exists) {
            ConnectApi.CredentialInput input = new ConnectApi.CredentialInput();
            input.externalCredential = externalCredential;
            input.principalName = principal;
            input.principalType = ConnectApi.CredentialPrincipalType.NamedPrincipal;
            input.authenticationProtocol = ConnectApi.CredentialAuthenticationProtocol.OAuth;
            input.authenticationProtocolVariant =
                ConnectApi.CredentialAuthenticationProtocolVariant.ClientCredentialsClientSecretBasic;
            ConnectApi.CredentialValueInput key = new ConnectApi.CredentialValueInput();
            key.value = clientId;
            key.encrypted = false;
            ConnectApi.CredentialValueInput secret = new ConnectApi.CredentialValueInput();
            secret.value = clientSecret;
            secret.encrypted = true;
            input.credentials = new Map<String, ConnectApi.CredentialValueInput>{
                'clientId' => key, 'clientSecret' => secret };
            if (exists) {
                ConnectApi.NamedCredentials.updateCredential(input);
            } else {
                ConnectApi.NamedCredentials.createCredential(input);
            }
        }
    }
}
