String mdUrl = BlogBringDeveloDocsCtrl.convertToMarkdownUrl('https://developer.salesforce.com/docs/platform/lwc/guide/wire-using.html');
System.debug('=== Converted MD URL ===
' + mdUrl);

String prompt = BlogBringDeveloDocsCtrl.generateAiPromptContext(mdUrl, 'LWC Wire Best Practices');
System.debug('=== Generated AI Prompt Context ===
' + prompt);
