/**
 * @description AL_SetupController with ConnectApi replaced by an in-memory gateway.
 */
@IsTest
private class AL_SetupControllerTest {
    private static final Integer HTTP_OK = 200;

    /** In-memory stand-in for ConnectApi.NamedCredentials. */
    private class FakeGateway extends AL_SetupController.Gateway {
        String currentNamedCredentialUrl = 'https://login.salesforce.com';
        String currentTokenUrl = 'https://login.salesforce.com/services/oauth2/token';
        Boolean isSecretSaved = false;
        Integer writeCount = 0;
        Boolean isFailingWrites = false;

        public override String namedCredentialUrl(String namedCredential) {
            return currentNamedCredentialUrl;
        }
        public override String externalCredentialName(String namedCredential) {
            return 'AL_Self_EC';
        }
        public override void updateNamedCredentialUrl(String namedCredential, String url) {
            recordWrite();
            currentNamedCredentialUrl = url;
        }
        public override String tokenUrl(String externalCredential) {
            return currentTokenUrl;
        }
        public override void updateTokenUrl(String externalCredential, String url) {
            recordWrite();
            currentTokenUrl = url;
        }
        public override Boolean hasSecret(String externalCredential, String principal) {
            return isSecretSaved;
        }
        public override void saveSecret(String externalCredential, String principal, String clientId, String clientSecret, Boolean credentialExists) {
            recordWrite();
            isSecretSaved = true;
        }
        private void recordWrite() {
            if (isFailingWrites) {
                throw new AL_ToolingClient.ToolingException('Insufficient privileges');
            }
            writeCount++;
        }
    }

    private class MissingGateway extends AL_SetupController.Gateway {
        public override String externalCredentialName(String namedCredential) {
            throw new AL_ToolingClient.ToolingException('Named credential not found');
        }
    }

    private class StatusMock implements HttpCalloutMock {
        Integer statusCode;
        StatusMock(Integer statusCode) {
            this.statusCode = statusCode;
        }
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(statusCode);
            response.setBody('{"records":[]}');
            return response;
        }
    }

    @IsTest
    static void configuresEverythingOnceAndIsIdempotent() {
        FakeGateway fakeGateway = new FakeGateway();
        AL_SetupController.gateway = fakeGateway;

        AL_SetupController.SetupState stateBefore = AL_SetupController.getState();
        Assert.isTrue(stateBefore.found);
        Assert.isFalse(stateBefore.urlReady);
        Assert.isFalse(stateBefore.tokenReady);
        Assert.isFalse(stateBefore.secretSaved);
        Assert.areEqual('AL_Self_EC', stateBefore.externalCredential);

        Assert.isTrue(AL_SetupController.setNamedCredentialUrl().changed);
        Assert.isTrue(AL_SetupController.setTokenEndpoint().changed);
        Assert.isTrue(AL_SetupController.saveClientCredentials(' key ', ' secret ').ok);

        AL_SetupController.SetupState stateAfter = AL_SetupController.getState();
        Assert.isTrue(stateAfter.urlReady);
        Assert.isTrue(stateAfter.tokenReady);
        Assert.isTrue(stateAfter.secretSaved);

        Assert.isFalse(AL_SetupController.setNamedCredentialUrl().changed, 'URL already set');
        Assert.isFalse(AL_SetupController.setTokenEndpoint().changed, 'Token URL already set');
        Assert.areEqual(3, fakeGateway.writeCount, 'One write per step, none when nothing changed');
    }

    @IsTest
    static void rejectsBlankSecretsAndReportsWriteErrors() {
        FakeGateway fakeGateway = new FakeGateway();
        fakeGateway.isFailingWrites = true;
        AL_SetupController.gateway = fakeGateway;

        Assert.isFalse(AL_SetupController.saveClientCredentials('key', ' ').ok, 'Blank secret rejected');
        AL_SetupController.StepResult failedStep = AL_SetupController.setNamedCredentialUrl();
        Assert.isFalse(failedStep.ok);
        Assert.isTrue(failedStep.advice.contains('System Administrator'), failedStep.advice);
        Assert.isFalse(AL_SetupController.setTokenEndpoint().ok);
        Assert.isFalse(AL_SetupController.saveClientCredentials('key', 'secret').ok);
    }

    @IsTest
    static void testConnectionMapsStatusCodes() {
        Test.setMock(HttpCalloutMock.class, new StatusMock(HTTP_OK));
        Test.startTest();
        AL_SetupController.StepResult connectionResult = AL_SetupController.testConnection();
        Test.stopTest();
        Assert.isTrue(connectionResult.ok);

        Assert.isFalse(AL_SetupController.diagnoseStatus(302, 'Found', 'https://example.com').ok);
        Assert.isTrue(AL_SetupController.diagnoseStatus(401, 'Unauthorized', null).advice.contains('consumer key'));
        Assert.isTrue(AL_SetupController.diagnoseStatus(403, 'Forbidden', null).advice.contains('API Enabled'));
        Assert.isFalse(AL_SetupController.diagnoseStatus(500, 'Server Error', null).ok);
    }

    @IsTest
    static void diagnosesCalloutExceptions() {
        Assert.isTrue(AL_SetupController.diagnoseException('invalid_grant: no client credentials user enabled').advice.contains('Run As'));
        Assert.isTrue(AL_SetupController.diagnoseException('invalid_client_id').advice.contains('minutes'));
        Assert.isTrue(AL_SetupController.diagnoseException('We couldn\'t access the credential(s)').advice.contains('permission set'));
        Assert.isFalse(AL_SetupController.diagnoseException(null).ok);
    }

    @IsTest
    static void stateReportsMissingNamedCredential() {
        AL_SetupController.gateway = new MissingGateway();
        AL_SetupController.SetupState setupState = AL_SetupController.getState();
        Assert.isFalse(setupState.found);
        Assert.isNotNull(setupState.message);
    }
}
