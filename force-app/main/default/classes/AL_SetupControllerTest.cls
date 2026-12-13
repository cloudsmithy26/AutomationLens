@IsTest
private class AL_SetupControllerTest {

    /** In-memory stand-in for ConnectApi.NamedCredentials. */
    private class FakeGateway extends AL_SetupController.Gateway {
        String namedCredentialUrl = 'https://login.salesforce.com';
        String tokenUrl = 'https://login.salesforce.com/services/oauth2/token';
        Boolean secretSaved = false;
        Integer writes = 0;
        Boolean failWrites = false;

        public override String namedCredentialUrl(String namedCredential) { return namedCredentialUrl; }
        public override String externalCredentialName(String namedCredential) { return 'AL_Self_EC'; }
        public override void updateNamedCredentialUrl(String namedCredential, String url) {
            write();
            namedCredentialUrl = url;
        }
        public override String tokenUrl(String externalCredential) { return tokenUrl; }
        public override void updateTokenUrl(String externalCredential, String url) {
            write();
            tokenUrl = url;
        }
        public override Boolean hasSecret(String externalCredential, String principal) { return secretSaved; }
        public override void saveSecret(String externalCredential, String principal, String clientId,
                String clientSecret, Boolean exists) {
            write();
            secretSaved = true;
        }
        private void write() {
            if (failWrites) {
                throw new AL_ToolingClient.ToolingException('Insufficient privileges');
            }
            writes++;
        }
    }

    private class StatusMock implements HttpCalloutMock {
        Integer code;
        StatusMock(Integer code) { this.code = code; }
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(code);
            response.setBody('{"records":[]}');
            return response;
        }
    }

    @IsTest
    static void configuresEverythingOnceAndIsIdempotent() {
        FakeGateway fake = new FakeGateway();
        AL_SetupController.gateway = fake;

        AL_SetupController.SetupState before = AL_SetupController.getState();
        Assert.isTrue(before.found);
        Assert.isFalse(before.urlReady);
        Assert.isFalse(before.tokenReady);
        Assert.isFalse(before.secretSaved);
        Assert.areEqual('AL_Self_EC', before.externalCredential);

        Assert.isTrue(AL_SetupController.setNamedCredentialUrl().changed);
        Assert.isTrue(AL_SetupController.setTokenEndpoint().changed);
        Assert.isTrue(AL_SetupController.saveClientCredentials(' key ', ' secret ').ok);

        AL_SetupController.SetupState after = AL_SetupController.getState();
        Assert.isTrue(after.urlReady);
        Assert.isTrue(after.tokenReady);
        Assert.isTrue(after.secretSaved);

        Assert.isFalse(AL_SetupController.setNamedCredentialUrl().changed, 'URL already set');
        Assert.isFalse(AL_SetupController.setTokenEndpoint().changed, 'token URL already set');
        Assert.areEqual(3, fake.writes);
    }

    @IsTest
    static void rejectsBlankSecretsAndReportsWriteErrors() {
        FakeGateway fake = new FakeGateway();
        fake.failWrites = true;
        AL_SetupController.gateway = fake;

        Assert.isFalse(AL_SetupController.saveClientCredentials('key', ' ').ok);
        AL_SetupController.StepResult failed = AL_SetupController.setNamedCredentialUrl();
        Assert.isFalse(failed.ok);
        Assert.isTrue(failed.advice.contains('System Administrator'));
        Assert.isFalse(AL_SetupController.setTokenEndpoint().ok);
        Assert.isFalse(AL_SetupController.saveClientCredentials('key', 'secret').ok);
    }

    @IsTest
    static void testConnectionMapsStatusCodes() {
        Test.setMock(HttpCalloutMock.class, new StatusMock(200));
        Test.startTest();
        AL_SetupController.StepResult ok = AL_SetupController.testConnection();
        Test.stopTest();
        Assert.isTrue(ok.ok);

        Assert.isFalse(AL_SetupController.diagnoseStatus(302, 'Found', 'https://x').ok);
        Assert.isTrue(AL_SetupController.diagnoseStatus(401, 'Unauthorized', null).advice.contains('consumer key'));
        Assert.isTrue(AL_SetupController.diagnoseStatus(403, 'Forbidden', null).advice.contains('API Enabled'));
        Assert.isFalse(AL_SetupController.diagnoseStatus(500, 'Server Error', null).ok);
    }

    @IsTest
    static void diagnosesCalloutExceptions() {
        Assert.isTrue(AL_SetupController.diagnoseException('invalid_grant: no client credentials user enabled')
            .advice.contains('Run As'));
        Assert.isTrue(AL_SetupController.diagnoseException('invalid_client_id').advice.contains('minutes'));
        Assert.isTrue(AL_SetupController.diagnoseException('We couldn\'t access the credential(s)')
            .advice.contains('permission set'));
        Assert.isFalse(AL_SetupController.diagnoseException(null).ok);
    }

    @IsTest
    static void stateReportsMissingNamedCredential() {
        AL_SetupController.gateway = new MissingGateway();
        AL_SetupController.SetupState state = AL_SetupController.getState();
        Assert.isFalse(state.found);
        Assert.isNotNull(state.message);
    }

    private class MissingGateway extends AL_SetupController.Gateway {
        public override String externalCredentialName(String namedCredential) {
            throw new AL_ToolingClient.ToolingException('Named credential not found');
        }
    }
}
