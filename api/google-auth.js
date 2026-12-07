module.exports = async function handler(req, res) {
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST');
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const clientSecret = process.env.GOOGLE_WEB_CLIENT_SECRET;
  const clientId =
    process.env.GOOGLE_WEB_CLIENT_ID ||
    '51118516994-iam9jhqlfuueeatl836slsn39n51s9eo.apps.googleusercontent.com';

  if (!clientSecret) {
    return res.status(500).json({
      error: 'GOOGLE_WEB_CLIENT_SECRET is not configured on Vercel.',
    });
  }

  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : req.body || {};
    const { code, code_verifier: codeVerifier, redirect_uri: redirectUri } = body;

    if (!code || !codeVerifier || !redirectUri) {
      return res.status(400).json({
        error: 'Missing required parameters: code, code_verifier, redirect_uri.',
      });
    }

    const form = new URLSearchParams({
      client_id: clientId,
      client_secret: clientSecret,
      code,
      code_verifier: codeVerifier,
      redirect_uri: redirectUri,
      grant_type: 'authorization_code',
    });

    const tokenResp = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: form.toString(),
    });

    const data = await tokenResp.json();
    if (!tokenResp.ok || !data.id_token) {
      return res.status(400).json({
        error: data.error_description || data.error || 'Token exchange failed.',
      });
    }

    return res.status(200).json({ id_token: data.id_token });
  } catch (err) {
    return res.status(500).json({ error: String(err) });
  }
};
