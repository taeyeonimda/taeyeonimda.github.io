@IsTest
private class BlogBringDeveloDocsTest {

    @IsTest
    static void testGetLlmsIndexLinks() {
        Test.startTest();
        List<BlogBringDeveloDocsCtrl.DocIndexDto> result = BlogBringDeveloDocsCtrl.getLlmsIndexLinks();
        Test.stopTest();
        
        System.assertNotEquals(0, result.size(), 'Index links should be returned');
        System.assert(result[0].mdUrl.endsWith('.md'), 'MD URL should end with .md');
    }

    @IsTest
    static void testConvertToMarkdownUrl() {
        Test.startTest();
        String md1 = BlogBringDeveloDocsCtrl.convertToMarkdownUrl('https://developer.salesforce.com/test.html');
        String md2 = BlogBringDeveloDocsCtrl.convertToMarkdownUrl('https://developer.salesforce.com/test');
        String md3 = BlogBringDeveloDocsCtrl.convertToMarkdownUrl('');
        Test.stopTest();

        System.assertEquals('https://developer.salesforce.com/test.md', md1);
        System.assertEquals('https://developer.salesforce.com/test.md', md2);
        System.assertEquals('', md3);
    }

    @IsTest
    static void testGenerateAiPromptContextAndSampleData() {
        Test.startTest();
        String createRes = BlogBringDeveloDocsCtrl.createSampleData();
        String prompt = BlogBringDeveloDocsCtrl.generateAiPromptContext('https://developer.salesforce.com/docs/guide.html', 'Apex Security');
        Test.stopTest();

        System.assert(createRes.contains('successfully'), 'Sample data creation response string verified');
        System.assert(prompt.contains('AI Context Prompt Generator'), 'Generated prompt should include header');
        System.assert(prompt.contains('AI Docs Demo Partner'), 'Generated prompt should include created account name');
    }
}
