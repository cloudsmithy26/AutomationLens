/**
 * @description Backs the AutomationLens Setup tab.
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

    /**
     * @description State of the packaged credentials.
     */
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

    /**
     * @description Outcome of one setup step, with advice when it failed.
     */
    public class StepResult {
        @AuraEnabled public Boolean ok;
        @AuraEnabled public Boolean changed = false;
        @AuraEnabled public String detail;
        @AuraEnabled public String advice;

        StepResult(Boolean succeeded, String detail, String advice) {
            this.ok = succeeded;
            this.detail = detail;
            this.advice = advice;
        }
    }

    /**
     * @description Current state of the packaged credentials, for the Setup tab checklist.
     * @return the state; message is set when the credentials cannot be read
     */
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
        } catch (Exception readException) {
            // Shown on the Setup tab, for example when AL_Self was not deployed.
            state.message = readException.getMessage();
        }
        return state;
    }

    /**
     * @description Step A: points the Named Credential at this org's My Domain URL.
     * @return the step result
     */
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
        } catch (Exception writeException) {
            return writeFailed(writeException);
        }
    }

    /**
     * @description Step B: sets the External Credential's token endpoint to this org's OAuth token URL.
     * @return the step result
     */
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
        } catch (Exception writeException) {
            return writeFailed(writeException);
        }
    }

    /**
     * @description Step C: saves the External Client App's consumer key and secret on the Admin principal.
     * @param clientId the consumer key
     * @param clientSecret the consumer secret
     * @return the step result
     */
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
        } catch (Exception writeException) {
            return writeFailed(writeException);
        }
    }

    /**
     * @description Step D: one Tooling API query through the Named Credential, with a diagnosis on failure.
     * @return the step result
     */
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
        } catch (Exception calloutException) {
            return diagnoseException(calloutException.getMessage());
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

    private static StepResult writeFailed(Exception writeException) {
        return new StepResult(false, writeException.getMessage(),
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

    /**
     * @description Thin wrapper over ConnectApi.NamedCredentials so tests can replace it.
     */
    public virtual class Gateway {
        /**
         * @description URL of a Named Credential.
         * @param namedCredential the developer name
         * @return the callout URL
         */
        public virtual String namedCredentialUrl(String namedCredential) {
            return ConnectApi.NamedCredentials.getNamedCredential(namedCredential).calloutUrl;
        }

        /**
         * @description External Credential linked to a Named Credential.
         * @param namedCredential the developer name
         * @return the first linked External Credential, or null
         */
        public virtual String externalCredentialName(String namedCredential) {
            List<ConnectApi.ExternalCredential> listLinked =
                ConnectApi.NamedCredentials.getNamedCredential(namedCredential).externalCredentials;
            return listLinked == null || listLinked.isEmpty() ? null : listLinked[0].developerName;
        }

        /**
         * @description Sets a Named Credential's URL, keeping its other settings.
         * @param namedCredential the developer name
         * @param url the new URL
         */
        public virtual void updateNamedCredentialUrl(String namedCredential, String url) {
            ConnectApi.NamedCredential currentCredential = ConnectApi.NamedCredentials.getNamedCredential(namedCredential);
            ConnectApi.NamedCredentialInput credentialInput = new ConnectApi.NamedCredentialInput();
            credentialInput.developerName = currentCredential.developerName;
            credentialInput.masterLabel = currentCredential.masterLabel;
            credentialInput.type = currentCredential.type;
            credentialInput.calloutUrl = url;
            credentialInput.externalCredentials = new List<ConnectApi.ExternalCredentialInput>();
            for (ConnectApi.ExternalCredential linkedCredential : currentCredential.externalCredentials) {
                ConnectApi.ExternalCredentialInput credentialReference = new ConnectApi.ExternalCredentialInput();
                credentialReference.developerName = linkedCredential.developerName;
                credentialInput.externalCredentials.add(credentialReference);
            }
            ConnectApi.NamedCredentialCalloutOptionsInput calloutOptions = new ConnectApi.NamedCredentialCalloutOptionsInput();
            calloutOptions.generateAuthorizationHeader = currentCredential.calloutOptions.generateAuthorizationHeader;
            calloutOptions.allowMergeFieldsInHeader = currentCredential.calloutOptions.allowMergeFieldsInHeader;
            calloutOptions.allowMergeFieldsInBody = currentCredential.calloutOptions.allowMergeFieldsInBody;
            credentialInput.calloutOptions = calloutOptions;
            ConnectApi.NamedCredentials.updateNamedCredential(namedCredential, credentialInput);
        }

        /**
         * @description Token endpoint of an External Credential.
         * @param externalCredential the developer name
         * @return the AuthProviderUrl parameter, or null
         */
        public virtual String tokenUrl(String externalCredential) {
            for (ConnectApi.ExternalCredentialParameter parameter :
                    ConnectApi.NamedCredentials.getExternalCredential(externalCredential).parameters) {
                if (parameter.parameterType == ConnectApi.ExternalCredentialParameterType.AuthProviderUrl) {
                    return parameter.parameterValue;
                }
            }
            return null;
        }

        /**
         * @description Sets an External Credential's token endpoint, keeping its principals and their access.
         * @param externalCredential the developer name
         * @param url the new token endpoint
         */
        public virtual void updateTokenUrl(String externalCredential, String url) {
            ConnectApi.ExternalCredential currentCredential = ConnectApi.NamedCredentials.getExternalCredential(externalCredential);
            ConnectApi.ExternalCredentialInput credentialInput = new ConnectApi.ExternalCredentialInput();
            credentialInput.developerName = currentCredential.developerName;
            credentialInput.masterLabel = currentCredential.masterLabel;
            credentialInput.authenticationProtocol = currentCredential.authenticationProtocol;
            credentialInput.authenticationProtocolVariant = currentCredential.authenticationProtocolVariant;
            credentialInput.parameters = new List<ConnectApi.ExternalCredentialParameterInput>();
            for (ConnectApi.ExternalCredentialParameter parameter : currentCredential.parameters) {
                ConnectApi.ExternalCredentialParameterInput parameterCopy = new ConnectApi.ExternalCredentialParameterInput();
                parameterCopy.parameterName = parameter.parameterName;
                parameterCopy.parameterType = parameter.parameterType;
                parameterCopy.parameterValue = parameter.parameterType == ConnectApi.ExternalCredentialParameterType.AuthProviderUrl
                    ? url : parameter.parameterValue;
                credentialInput.parameters.add(parameterCopy);
            }
            // Principal access from permission sets is kept by the update.
            credentialInput.principals = new List<ConnectApi.ExternalCredentialPrincipalInput>();
            for (ConnectApi.ExternalCredentialPrincipal principal : currentCredential.principals) {
                ConnectApi.ExternalCredentialPrincipalInput principalCopy = new ConnectApi.ExternalCredentialPrincipalInput();
                principalCopy.principalName = principal.principalName;
                principalCopy.principalType = principal.principalType;
                principalCopy.sequenceNumber = principal.sequenceNumber;
                credentialInput.principals.add(principalCopy);
            }
            ConnectApi.NamedCredentials.updateExternalCredential(externalCredential, credentialInput);
        }

        /**
         * @description Checks whether a principal has a client id saved.
         * @param externalCredential the developer name
         * @param principal the principal name
         * @return true when saved
         */
        public virtual Boolean hasSecret(String externalCredential, String principal) {
            ConnectApi.Credential credential = ConnectApi.NamedCredentials.getCredential(
                externalCredential, principal, ConnectApi.CredentialPrincipalType.NamedPrincipal);
            return credential != null && credential.credentials != null && credential.credentials.containsKey('clientId');
        }

        /**
         * @description Saves a client id and secret on a principal.
         * @param externalCredential the developer name
         * @param principal the principal name
         * @param clientId the consumer key
         * @param clientSecret the consumer secret, stored encrypted
         * @param credentialExists true to update an existing credential, false to create it
         */
        public virtual void saveSecret(String externalCredential, String principal, String clientId, String clientSecret,
                Boolean credentialExists) {
            ConnectApi.CredentialInput credentialInput = new ConnectApi.CredentialInput();
            credentialInput.externalCredential = externalCredential;
            credentialInput.principalName = principal;
            credentialInput.principalType = ConnectApi.CredentialPrincipalType.NamedPrincipal;
            credentialInput.authenticationProtocol = ConnectApi.CredentialAuthenticationProtocol.OAuth;
            credentialInput.authenticationProtocolVariant =
                ConnectApi.CredentialAuthenticationProtocolVariant.ClientCredentialsClientSecretBasic;
            ConnectApi.CredentialValueInput clientIdValue = new ConnectApi.CredentialValueInput();
            clientIdValue.value = clientId;
            clientIdValue.encrypted = false;
            ConnectApi.CredentialValueInput clientSecretValue = new ConnectApi.CredentialValueInput();
            clientSecretValue.value = clientSecret;
            clientSecretValue.encrypted = true;
            credentialInput.credentials = new Map<String, ConnectApi.CredentialValueInput>{
                'clientId' => clientIdValue, 'clientSecret' => clientSecretValue };
            if (credentialExists) {
                ConnectApi.NamedCredentials.updateCredential(credentialInput);
            } else {
                ConnectApi.NamedCredentials.createCredential(credentialInput);
            }
        }
    }
}
