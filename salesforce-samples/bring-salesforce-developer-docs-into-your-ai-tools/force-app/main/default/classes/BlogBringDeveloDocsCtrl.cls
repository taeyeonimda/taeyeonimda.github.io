public with sharing class BlogBringDeveloDocsCtrl {

    public class DocIndexDto {
        @AuraEnabled public String title;
        @AuraEnabled public String category;
        @AuraEnabled public String url;
        @AuraEnabled public String mdUrl;
        
        public DocIndexDto(String title, String category, String url) {
            this.title = title;
            this.category = category;
            this.url = url;
            this.mdUrl = convertToMd(url);
        }
        
        private String convertToMd(String htmlUrl) {
            if (String.isBlank(htmlUrl)) return '';
            if (htmlUrl.endsWith('.html')) {
                return htmlUrl.substring(0, htmlUrl.length() - 5) + '.md';
            }
            return htmlUrl + '.md';
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<DocIndexDto> getLlmsIndexLinks() {
        List<DocIndexDto> listDocs = new List<DocIndexDto>();
        listDocs.add(new DocIndexDto('Global llms.txt Index', 'Root Index', 'https://developer.salesforce.com/docs/llms.txt'));
        listDocs.add(new DocIndexDto('LWC Developer Guide', 'Lightning Web Components', 'https://developer.salesforce.com/docs/platform/lwc/guide/wire-using.html'));
        listDocs.add(new DocIndexDto('Apex Developer Guide', 'Apex Programming', 'https://developer.salesforce.com/docs/atlas.en-us.apexcode.meta/apexcode/apex_dev_guide.html'));
        listDocs.add(new DocIndexDto('Agentforce Developer Guide', 'AI & Agents', 'https://developer.salesforce.com/docs/agentforce/guide/overview.html'));
        return listDocs;
    }

    @AuraEnabled
    public static String convertToMarkdownUrl(String inputUrl) {
        if (String.isBlank(inputUrl)) {
            return '';
        }
        String cleanUrl = inputUrl.trim();
        if (cleanUrl.endsWith('.html')) {
            return cleanUrl.substring(0, cleanUrl.length() - 5) + '.md';
        } else if (!cleanUrl.endsWith('.md')) {
            return cleanUrl + '.md';
        }
        return cleanUrl;
    }

    @AuraEnabled
    public static String generateAiPromptContext(String docUrl, String contextTopic) {
        String mdUrl = convertToMarkdownUrl(docUrl);
        
        List<Account> recentAccounts = [
            SELECT Id, Name, Industry, AnnualRevenue, Rating
            FROM Account
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 3
        ];
        
        String accountDataSnippet = '';
        if (recentAccounts.isEmpty()) {
            accountDataSnippet = '- System note: No Accounts found. Click Create Sample Accounts to populate test data.\n';
        } else {
            for (Account acc : recentAccounts) {
                accountDataSnippet += String.format(
                    '- Account Name: {0} | Industry: {1} | Revenue: {2} | Rating: {3}\n',
                    new List<Object>{
                        acc.Name,
                        acc.Industry != null ? acc.Industry : 'N/A',
                        acc.AnnualRevenue != null ? String.valueOf(acc.AnnualRevenue) : 'N/A',
                        acc.Rating != null ? acc.Rating : 'N/A'
                    }
                );
            }
        }

        String prompt = '# AI Context Prompt Generator\n\n'
            + '## Target Salesforce Documentation\n'
            + '- Original Web URL: ' + (String.isBlank(docUrl) ? 'N/A' : docUrl) + '\n'
            + '- Direct Markdown (.md) URL: ' + (String.isBlank(mdUrl) ? 'N/A' : mdUrl) + '\n'
            + '- Index Reference: https://developer.salesforce.com/docs/llms.txt\n\n'
            + '## Topic & Request Details\n'
            + 'Topic: ' + (String.isBlank(contextTopic) ? 'General LWC/Apex Development' : contextTopic) + '\n\n'
            + '## Sample Record Context (Account)\n'
            + accountDataSnippet + '\n'
            + '## System Instructions for LLM / Cursor\n'
            + '1. Fetch context strictly using the .md documentation URL above to save prompt tokens.\n'
            + '2. Follow Salesforce Security Best Practices (WITH USER_MODE, FLS, CRUD checks).\n'
            + '3. Provide clean Apex or LWC code snippet with modern Javascript syntax.\n';

        return prompt;
    }

    @AuraEnabled
    public static String createSampleData() {
        try {
            List<Account> sampleAccounts = new List<Account>();
            sampleAccounts.add(new Account(
                Name = 'AI Docs Demo Partner',
                Industry = 'Technology',
                AnnualRevenue = 5000000,
                Rating = 'Hot'
            ));
            sampleAccounts.add(new Account(
                Name = 'LLM Assistant Corp',
                Industry = 'Consulting',
                AnnualRevenue = 1200000,
                Rating = 'Warm'
            ));
            insert as user sampleAccounts;
            return 'Sample accounts successfully created!';
        } catch (Exception e) {
            throw new AuraHandledException('Failed to create sample data: ' + e.getMessage());
        }
    }
}
