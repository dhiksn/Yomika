/**
 * PROJECT     : Qwen3 Coder
 * AUTHOR      : BINTANG
 * CREATOR     : BINTANG
 * DESCRIPTION : Chat With qwen3 coder AI
 * USAGE       : node qwen3.js "halo"
 **/

const https = require('https');

class FreeAIUnlimited {
    constructor() {
        this.apiUrl = 'api.free.ai';
        this.endpoint = '/v1/chat/';
        this.model = 'qwen3-coder';
        this.userId = null;
        this.conversation = [];
    }

    generateUserId() {
        this.userId = `user_${Date.now()}_${Math.random().toString(36).substring(2, 10)}`;
        return this.userId;
    }

    async chat(message) {
        if (!this.userId) this.generateUserId();

        this.conversation.push({ role: 'user', content: message });

        const payload = {
            messages: this.conversation,
            model: this.model,
            stream: true,
            lang: 'en'
        };

        const postData = JSON.stringify(payload);

        return new Promise((resolve) => {
            let fullAnswer = '';
            
            const options = {
                hostname: this.apiUrl,
                port: 443,
                path: this.endpoint,
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json',
                    'X-User-Id': this.userId,
                    'Content-Length': Buffer.byteLength(postData),
                    'User-Agent': 'Mozilla/5.0'
                }
            };

            const req = https.request(options, (res) => {
                let buffer = '';
                
                res.on('data', (chunk) => {
                    buffer += chunk.toString();
                    const lines = buffer.split('\n');
                    buffer = lines.pop();
                    
                    for (const line of lines) {
                        if (line.startsWith('data: ')) {
                            const jsonStr = line.slice(6);
                            if (jsonStr === '[DONE]') continue;
                            
                            try {
                                const parsed = JSON.parse(jsonStr);
                                const content = parsed.choices?.[0]?.delta?.content;
                                if (content) {
                                    fullAnswer += content;
                                }
                            } catch(e) {}
                        }
                    }
                });
                
                res.on('end', () => {
                    if (fullAnswer) {
                        this.conversation.push({ role: 'assistant', content: fullAnswer });
                    }
                    
                    resolve({
                        success: true,
                        author: 'BINTANG',
                        creator: 'BINTANG',
                        data: {
                            question: message,
                            answer: fullAnswer,
                            model: this.model
                        }
                    });
                });
            });
            
            req.on('error', (error) => {
                resolve({
                    success: false,
                    author: 'BINTANG',
                    creator: 'BINTANG',
                    error: error.message
                });
            });
            
            req.write(postData);
            req.end();
        });
    }

    reset() {
        this.userId = null;
        this.conversation = [];
    }
}

async function main() {
    const args = process.argv.slice(2);
    const freeai = new FreeAIUnlimited();
    
    if (args.length === 0) {
        console.log(JSON.stringify({
            success: false,
            author: 'BINTANG',
            creator: 'BINTANG',
            error: 'Usage: node qwen3.js "your question"'
        }, null, 2));
        process.exit(0);
    }
    
    const message = args.join(' ');
    const result = await freeai.chat(message);
    console.log(JSON.stringify(result, null, 2));
}

main();