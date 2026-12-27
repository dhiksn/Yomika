/**
 * PROJECT      : Kaylleno AI 
 * AUTHOR       : BINTANG
 * CREATOR      : BINTANG
 * DESC         : chat dengan kaylleno ai model gemini 3.1 flash support session
 * USAGE        : node kaylleno.js "halo"
 *              : node kaylleno.js --session chat2 "apa kabar?"
 **/

const https = require('https');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

class KayllenoAI {
    constructor() {
        this.baseUrl = 'https://kaylleno-ai.netlify.app';
        this.apiUrl = '/api/chat';
        this.userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36';
        this.sessionFile = path.join(__dirname, 'sessions.json');
        this.sessions = this.loadSessions();
    }

    loadSessions() {
        try {
            if (fs.existsSync(this.sessionFile)) {
                return JSON.parse(fs.readFileSync(this.sessionFile, 'utf8'));
            }
        } catch (e) {}
        return {};
    }

    saveSessions() {
        try {
            fs.writeFileSync(this.sessionFile, JSON.stringify(this.sessions, null, 2));
        } catch (e) {}
    }

    generateId() {
        const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
        let result = '';
        for (let i = 0; i < 14; i++) {
            result += chars.charAt(Math.floor(Math.random() * chars.length));
        }
        return result;
    }

    generateMessageId() {
        const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
        let result = '';
        for (let i = 0; i < 14; i++) {
            result += chars.charAt(Math.floor(Math.random() * chars.length));
        }
        return result;
    }

    getSession(sessionId) {
        if (!this.sessions[sessionId]) {
            this.sessions[sessionId] = {
                id: sessionId,
                messages: [],
                images: [],
                created_at: new Date().toISOString(),
                updated_at: new Date().toISOString()
            };
            this.saveSessions();
        }
        return this.sessions[sessionId];
    }

    downloadImage(url) {
        return new Promise((resolve, reject) => {
            const filename = `kaylleno_${Date.now()}_${crypto.randomBytes(4).toString('hex')}.png`;
            const filepath = path.join(__dirname, filename);
            const file = fs.createWriteStream(filepath);

            const urlObj = new URL(url);
            const options = {
                hostname: urlObj.hostname,
                path: urlObj.pathname + urlObj.search,
                method: 'GET',
                headers: { 'User-Agent': this.userAgent },
                timeout: 30000
            };

            const req = https.request(options, (res) => {
                if (res.statusCode !== 200) {
                    fs.unlink(filepath, () => {});
                    reject(new Error(`HTTP ${res.statusCode}`));
                    return;
                }
                res.pipe(file);
                file.on('finish', () => {
                    file.close();
                    resolve(filepath);
                });
            });

            req.on('error', (err) => {
                fs.unlink(filepath, () => {});
                reject(err);
            });
            req.end();
        });
    }

    uploadToUguu(filepath, prompt, session) {
        return new Promise((resolve) => {
            const boundary = crypto.randomBytes(16).toString('hex');
            const filename = path.basename(filepath);
            const fileBuffer = fs.readFileSync(filepath);

            let formData = `--${boundary}\r\n`;
            formData += `Content-Disposition: form-data; name="file"; filename="${filename}"\r\n`;
            formData += `Content-Type: image/png\r\n\r\n`;
            formData += fileBuffer.toString('binary');
            formData += `\r\n--${boundary}--\r\n`;

            const options = {
                hostname: 'uguu.se',
                path: '/upload',
                method: 'POST',
                headers: {
                    'User-Agent': this.userAgent,
                    'Content-Type': `multipart/form-data; boundary=${boundary}`,
                    'Content-Length': Buffer.byteLength(formData, 'binary')
                },
                timeout: 30000
            };

            const req = https.request(options, (res) => {
                let data = '';
                res.on('data', (chunk) => data += chunk);
                res.on('end', () => {
                    fs.unlinkSync(filepath);
                    try {
                        const result = JSON.parse(data);
                        const url = result.url || result.file || result.link;
                        if (url) {
                            if (!session.images) session.images = [];
                            session.images.push({
                                prompt: prompt,
                                uploaded_url: url,
                                timestamp: new Date().toISOString()
                            });
                            this.saveSessions();
                            resolve(url);
                        } else {
                            resolve(null);
                        }
                    } catch (e) {
                        resolve(null);
                    }
                });
            });

            req.on('error', () => {
                fs.unlinkSync(filepath);
                resolve(null);
            });
            req.write(formData, 'binary');
            req.end();
        });
    }

    async processImage(url, prompt, session) {
        try {
            console.log('📥 Downloading image...');
            const filepath = await this.downloadImage(url);
            console.log('📤 Uploading to uguu.se...');
            const uploaded = await this.uploadToUguu(filepath, prompt, session);
            if (uploaded) {
                console.log('✅ Uploaded:', uploaded);
                return uploaded;
            }
            return null;
        } catch (error) {
            console.log('⚠️ Error:', error.message);
            return null;
        }
    }

    chat(prompt, sessionId = null) {
        return new Promise((resolve) => {
            const sid = sessionId || this.generateId();
            const session = this.getSession(sid);
            const messageId = this.generateMessageId();

            if (!session.messages) session.messages = [];
            if (!session.images) session.images = [];

            
            const history = session.messages.slice(-10);
            
            
            let context = '';
            for (const msg of history) {
                const role = msg.role === 'user' ? 'User' : 'Assistant';
                context += `${role}: ${msg.content}\n`;
            }

            
            let fullPrompt = prompt;
            if (context) {
                fullPrompt = `Previous conversation:\n${context}\nUser: ${prompt}`;
            }

            session.messages.push({
                role: 'user',
                content: prompt,
                timestamp: new Date().toISOString()
            });

            const payload = JSON.stringify({
                id: sid,
                messages: [{
                    parts: [{
                        type: 'text',
                        text: fullPrompt
                    }],
                    id: messageId,
                    role: 'user'
                }],
                trigger: 'submit-message'
            });

            const options = {
                hostname: 'kaylleno-ai.netlify.app',
                path: this.apiUrl,
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json',
                    'User-Agent': this.userAgent,
                    'Accept': 'text/event-stream',
                    'Origin': 'https://kaylleno-ai.netlify.app',
                    'Referer': 'https://kaylleno-ai.netlify.app/'
                }
            };

            const req = https.request(options, (res) => {
                let buffer = '';
                let fullResponse = '';
                let imageUrl = null;
                let imagePrompt = '';
                let uploadedUrl = null;
                let processing = false;

                res.on('data', (chunk) => {
                    buffer += chunk.toString();
                    const lines = buffer.split('\n');
                    buffer = lines.pop();

                    for (const line of lines) {
                        if (line.startsWith('data: ')) {
                            const data = line.slice(6);

                            if (data === '[DONE]') {
                                this.finalize(fullResponse, prompt, sid, messageId, imageUrl, imagePrompt, uploadedUrl, session, resolve);
                                continue;
                            }

                            try {
                                const json = JSON.parse(data);

                                if (json.type === 'text-delta' && json.delta) {
                                    fullResponse += json.delta;
                                }

                                if (json.type === 'tool-input-available' && json.toolName === 'generate_image') {
                                    imagePrompt = json.input?.prompt || '';
                                }

                                if (json.type === 'tool-output-available' && json.toolName === 'generate_image') {
                                    const output = json.output;
                                    if (output && output.ok && output.url && !processing) {
                                        imageUrl = output.url;
                                        processing = true;
                                        this.processImage(output.url, prompt, session).then((uploaded) => {
                                            if (uploaded) uploadedUrl = uploaded;
                                            processing = false;
                                        });
                                    }
                                }
                            } catch (e) {}
                        }
                    }
                });

                res.on('end', () => {
                    if (fullResponse) {
                        this.finalize(fullResponse, prompt, sid, messageId, imageUrl, imagePrompt, uploadedUrl, session, resolve);
                    }
                });
            });

            req.on('error', () => {});
            req.write(payload);
            req.end();
        });
    }

    async finalize(fullResponse, prompt, sid, messageId, imageUrl, imagePrompt, uploadedUrl, session, resolve) {
        if (!session.messages) session.messages = [];
        if (!session.images) session.images = [];

        if (!imageUrl) {
            const match = fullResponse.match(/!\[.*?\]\((https?:\/\/[^\s)]+)\)/);
            if (match) {
                imageUrl = match[1];
                const uploaded = await this.processImage(imageUrl, prompt, session);
                if (uploaded) uploadedUrl = uploaded;
            }
        }

        const existing = session.messages.some(m => 
            m.role === 'assistant' && m.content === fullResponse.trim()
        );

        if (!existing && fullResponse.trim()) {
            session.messages.push({
                role: 'assistant',
                content: fullResponse.trim(),
                timestamp: new Date().toISOString()
            });
        }

        session.updated_at = new Date().toISOString();
        this.saveSessions();

        resolve({
            success: true,
            author: 'BINTANG',
            creator: 'BINTANG',
            data: {
                question: prompt,
                answer: fullResponse.trim(),
                session_id: sid,
                message_id: messageId,
                image_url: uploadedUrl || imageUrl,
                original_image_url: imageUrl,
                image_prompt: imagePrompt,
                history: session.messages,
                total_messages: session.messages.length,
                total_images: session.images.length
            }
        });
    }

    listSessions() {
        const sessions = Object.keys(this.sessions).map(key => {
            const s = this.sessions[key];
            return {
                session_id: key,
                total_messages: (s.messages || []).length,
                total_images: (s.images || []).length,
                created_at: s.created_at,
                updated_at: s.updated_at,
                preview: (s.messages || []).length > 0
                    ? s.messages[0].content.substring(0, 50) + '...'
                    : 'Empty'
            };
        });

        return {
            success: true,
            author: 'BINTANG',
            creator: 'BINTANG',
            data: {
                total_sessions: sessions.length,
                sessions: sessions
            }
        };
    }

    deleteSession(sessionId) {
        if (this.sessions[sessionId]) {
            delete this.sessions[sessionId];
            this.saveSessions();
            return {
                success: true,
                author: 'BINTANG',
                creator: 'BINTANG',
                data: {
                    message: `Session ${sessionId} deleted`,
                    session_id: sessionId
                }
            };
        }
        return {
            success: false,
            author: 'BINTANG',
            creator: 'BINTANG',
            error: `Session ${sessionId} not found`
        };
    }
}

async function main() {
    const ai = new KayllenoAI();
    const args = process.argv.slice(2);

    if (args.length === 0) {
        console.log(JSON.stringify({
            success: false,
            author: 'BINTANG',
            creator: 'BINTANG',
            error: 'Usage: node kaylleno.js [options] "pesan"',
            options: [
                '--session SESSION_ID  : Pakai session yang sudah ada',
                '--history            : Lihat semua session',
                '--delete SESSION_ID  : Hapus session'
            ],
            example: 'node kaylleno.js "halo"',
            example2: 'node kaylleno.js --session chat2 "apa kabar?"',
            example3: 'node kaylleno.js "buatkan gambar ikan"'
        }, null, 2));
        return;
    }

    try {
        if (args[0] === '--history') {
            const result = ai.listSessions();
            console.log(JSON.stringify(result, null, 2));
            return;
        }

        if (args[0] === '--delete' && args[1]) {
            const result = ai.deleteSession(args[1]);
            console.log(JSON.stringify(result, null, 2));
            return;
        }

        let sessionId = null;
        let prompt = '';

        for (let i = 0; i < args.length; i++) {
            if (args[i] === '--session' && args[i + 1]) {
                sessionId = args[i + 1];
                i++;
            } else {
                prompt += (prompt ? ' ' : '') + args[i];
            }
        }

        if (!prompt) {
            console.log(JSON.stringify({
                success: false,
                author: 'BINTANG',
                creator: 'BINTANG',
                error: 'Prompt tidak boleh kosong'
            }, null, 2));
            return;
        }

        const result = await ai.chat(prompt, sessionId);
        console.log(JSON.stringify(result, null, 2));

    } catch (error) {
        console.log(JSON.stringify({
            success: false,
            author: 'BINTANG',
            creator: 'BINTANG',
            error: error.message
        }, null, 2));
    }
}

main();