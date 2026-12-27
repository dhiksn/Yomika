/**
 * PROJECT      : Asyntai AI 
 * AUTHOR       : BINTANG
 * CREATOR      : BINTANG
 * DESC         : Chat dengan AI Asyntai
 * USAGE        : node asyntai.js "halo"
 **/

const https = require('https');

class Asyntai {
    constructor() {
        this.baseURL = 'https://asyntai.com';
        this.apiURL = 'https://asyntai.com/api';
        this.widgetId = 'asyntai_2bcd9dfbae24';
        this.userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36';
    }

    async chat(message) {
        try {
            const sessionId = this.generateSessionId();

            await this.connectSession(sessionId);
            const reply = await this.sendMessage(message, sessionId);
            const cleanReply = this.cleanText(reply);

            return {
                success: true,
                author: 'BINTANG',
                creator: 'BINTANG',
                data: {
                    message: message,
                    reply: cleanReply
                }
            };
        } catch (error) {
            return {
                success: false,
                author: 'BINTANG',
                creator: 'BINTANG',
                error: error.message || 'Unknown error'
            };
        }
    }

    cleanText(text) {
        if (!text) return '';
        
        let cleaned = text;
        cleaned = cleaned.replace(/\\n/g, '\n');
        cleaned = cleaned.replace(/\\r/g, '');
        cleaned = cleaned.replace(/\\t/g, ' ');
        cleaned = cleaned.replace(/\\"/g, '"');
        cleaned = cleaned.replace(/\\'/g, "'");
        cleaned = cleaned.replace(/\n{3,}/g, '\n\n');
        cleaned = cleaned.replace(/\[([^\]]+)\]\([^)]+\)/g, '$1');
        cleaned = cleaned.trim();
        
        return cleaned;
    }

    generateSessionId() {
        const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
        let result = 'session_';
        for (let i = 0; i < 13; i++) {
            result += chars.charAt(Math.floor(Math.random() * chars.length));
        }
        return result;
    }

    async connectSession(sessionId) {
        const payload = JSON.stringify({
            session_id: sessionId,
            widget_id: this.widgetId,
            page_url: 'https://asyntai.com/id/'
        });

        const options = {
            hostname: 'asyntai.com',
            port: 443,
            path: '/api/session-connect/',
            method: 'POST',
            headers: {
                'Content-Type': 'application/json',
                'Content-Length': Buffer.byteLength(payload),
                'User-Agent': this.userAgent,
                'Origin': 'https://asyntai.com',
                'Referer': 'https://asyntai.com/id/'
            }
        };

        const result = await this.request(options, payload);
        if (result.status !== 'success') {
            throw new Error(result.message || 'Gagal connect session');
        }
        return result;
    }

    async sendMessage(message, sessionId) {
        const payload = JSON.stringify({
            widget_id: this.widgetId,
            message: message,
            session_id: sessionId,
            page_url: 'https://asyntai.com/id/',
            user_context: {
                'Is logged in': 'No'
            }
        });

        const options = {
            hostname: 'asyntai.com',
            port: 443,
            path: '/api/widget-chat/',
            method: 'POST',
            headers: {
                'Content-Type': 'application/json',
                'Content-Length': Buffer.byteLength(payload),
                'User-Agent': this.userAgent,
                'Origin': 'https://asyntai.com',
                'Referer': 'https://asyntai.com/id/'
            }
        };

        const result = await this.request(options, payload);
        if (result.status !== 'success') {
            throw new Error(result.message || 'Gagal kirim pesan');
        }

        return result.reply;
    }

    request(options, payload = null) {
        return new Promise((resolve, reject) => {
            const req = https.request(options, (res) => {
                let data = '';
                res.on('data', (chunk) => { data += chunk; });
                res.on('end', () => {
                    try {
                        const result = JSON.parse(data);
                        resolve(result);
                    } catch (e) {
                        reject(new Error(`Gagal parse response: ${e.message}`));
                    }
                });
            });

            req.on('error', reject);
            if (payload) {
                req.write(payload);
            }
            req.end();
        });
    }
}

async function main() {
    const args = process.argv.slice(2);
    const asyntai = new Asyntai();

    if (args.length === 0) {
        console.log(JSON.stringify({
            success: false,
            author: 'BINTANG',
            creator: 'BINTANG',
            error: 'Masukkan pertanyaan',
            usage: 'node asyntai.js "halo"'
        }, null, 2));
        process.exit(1);
    }

    try {
        const message = args.join(' ');
        const result = await asyntai.chat(message);
        console.log(JSON.stringify(result, null, 2));
    } catch (error) {
        console.log(JSON.stringify({
            success: false,
            author: 'BINTANG',
            creator: 'BINTANG',
            error: error.message || 'Unknown error'
        }, null, 2));
    }
}

if (require.main === module) {
    main();
}

module.exports = Asyntai;