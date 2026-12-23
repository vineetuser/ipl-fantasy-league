// Public browser configuration. The publishable key is intended for client-side use.
// Database access must remain protected by the Row Level Security policies in supabase/schema.sql.
(() => {
  const SUPABASE_URL = "https://mjorqmxmdhhjjgqpthiq.supabase.co";
  const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_2pXnm1_O8RFxwiThbKxmtA_X8z_IBIt";

  const byId = (id) => document.getElementById(id);
  const statusEl = byId("backendStatus");
  const authButton = byId("supabaseAuthBtn");
  const dialog = byId("supabaseAuthDialog");
  const emailInput = byId("supabaseAuthEmail");
  const passwordInput = byId("supabaseAuthPassword");
  const magicButton = byId("sendSupabaseMagicLink");
  const signInButton = byId("supabasePasswordSignIn");
  const createButton = byId("supabaseCreateAccount");
  const setPasswordButton = byId("supabaseSetPassword");
  const signOutButton = byId("supabaseSignOutBtn");
  const messageEl = byId("supabaseAuthMessage");
  let currentSession = null;

  function setMessage(message, isError = false) {
    if (!messageEl) return;
    messageEl.textContent = message;
    messageEl.style.color = isError ? "#ff9a94" : "#c4f36b";
  }

  function setBusy(button, busy, busyText, normalText) {
    if (!button) return;
    button.disabled = busy;
    button.textContent = busy ? busyText : normalText;
  }

  function setSession(session) {
    currentSession = session || null;
    const user = currentSession?.user || null;
    if (authButton) authButton.textContent = user ? "Account" : "Supabase sign in";
    if (signOutButton) signOutButton.hidden = !user;
    if (setPasswordButton) setPasswordButton.hidden = !user;
    if (emailInput) {
      if (user?.email) emailInput.value = user.email;
      emailInput.disabled = Boolean(user?.email);
    }
    if (passwordInput) passwordInput.autocomplete = user ? "new-password" : "current-password";
    if (user) {
      setMessage("Signed in as " + (user.email || "your account") + ". Set a password here to sign in on other devices. Tournament data is still local for now.");
    } else {
      setMessage("Enter your email and password. New account creation without email delivery works only while Confirm email is disabled in Supabase.");
    }
  }

  function showDialog() {
    if (dialog && typeof dialog.showModal === "function") dialog.showModal();
  }

  function readCredentials() {
    const email = (emailInput?.value || "").trim();
    const password = passwordInput?.value || "";
    if (!email) {
      setMessage("Enter your email address first.", true);
      emailInput?.focus();
      return null;
    }
    if (!password || password.length < 8) {
      setMessage("Enter a password with at least 8 characters.", true);
      passwordInput?.focus();
      return null;
    }
    return { email, password };
  }

  function handleError(error) {
    const raw = error?.message || "Unexpected authentication error.";
    if (/email not confirmed/i.test(raw)) {
      setMessage("This account's email is not confirmed. Use the existing phone session to set a password, or configure email delivery first.", true);
    } else if (/invalid login credentials/i.test(raw)) {
      setMessage("Email or password is incorrect. On the phone where you are already signed in, set a password first.", true);
    } else {
      setMessage(raw, true);
    }
  }

  async function runButton(button, busyText, normalText, action) {
    setBusy(button, true, busyText, normalText);
    try {
      const result = await action();
      if (result?.error) throw result.error;
      return result;
    } catch (error) {
      handleError(error);
      return null;
    } finally {
      setBusy(button, false, busyText, normalText);
    }
  }

  function init() {
    if (!window.supabase || typeof window.supabase.createClient !== "function") {
      if (statusEl) statusEl.textContent = "SUPABASE SDK UNAVAILABLE";
      if (authButton) authButton.disabled = true;
      return;
    }

    const client = window.supabase.createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
      auth: { autoRefreshToken: true, persistSession: true, detectSessionInUrl: true }
    });
    window.iplSupabase = client;

    if (statusEl) statusEl.textContent = "LOCAL DATA · CLOUD AUTH READY";
    if (authButton) authButton.addEventListener("click", showDialog);

    if (signInButton) {
      signInButton.addEventListener("click", async () => {
        const credentials = readCredentials();
        if (!credentials) return;
        const result = await runButton(signInButton, "Signing in…", "Sign in with password", () =>
          client.auth.signInWithPassword(credentials)
        );
        if (result?.data?.session) {
          setSession(result.data.session);
          setMessage("Signed in successfully as " + credentials.email + ".");
        }
      });
    }

    if (createButton) {
      createButton.addEventListener("click", async () => {
        const credentials = readCredentials();
        if (!credentials) return;
        const result = await runButton(createButton, "Creating account…", "Create new account", () =>
          client.auth.signUp({
            email: credentials.email,
            password: credentials.password,
            options: { emailRedirectTo: window.location.origin + window.location.pathname }
          })
        );
        if (result?.data?.session) {
          setSession(result.data.session);
          setMessage("Account created and signed in. Keep your password safe.");
        } else if (result?.data?.user) {
          setMessage("Account request received. If Confirm email is enabled, Supabase requires an email confirmation before sign-in.");
        }
      });
    }

    if (setPasswordButton) {
      setPasswordButton.addEventListener("click", async () => {
        if (!currentSession?.user) {
          setMessage("First sign in on this device using the email link already received.", true);
          return;
        }
        const password = passwordInput?.value || "";
        if (password.length < 8) {
          setMessage("Enter a new password with at least 8 characters.", true);
          passwordInput?.focus();
          return;
        }
        const result = await runButton(setPasswordButton, "Saving password…", "Set / update password on this device", () =>
          client.auth.updateUser({ password })
        );
        if (result?.data?.user) {
          if (passwordInput) passwordInput.value = "";
          setMessage("Password saved. You can now sign in on your desktop using this email and password.");
        }
      });
    }

    if (magicButton) {
      magicButton.addEventListener("click", async () => {
        const email = (emailInput?.value || "").trim();
        if (!email) {
          setMessage("Enter your email address first.", true);
          emailInput?.focus();
          return;
        }
        const result = await runButton(magicButton, "Sending link…", "Send email sign-in link (limited)", () =>
          client.auth.signInWithOtp({
            email,
            options: { emailRedirectTo: window.location.origin + window.location.pathname }
          })
        );
        if (result) setMessage("Sign-in link requested for " + email + ". Open it on the same device/browser where you want to sign in.");
      });
    }

    if (signOutButton) {
      signOutButton.addEventListener("click", async () => {
        const result = await runButton(signOutButton, "Signing out…", "Sign out", () => client.auth.signOut());
        if (result) {
          setSession(null);
          setMessage("Signed out.");
        }
      });
    }

    client.auth.getSession().then(({ data, error }) => {
      if (error) setMessage(error.message, true);
      else setSession(data.session);
    });

    client.auth.onAuthStateChange((_event, session) => setSession(session));
    setMessage("Supabase client loaded. Checking for an existing login session…");
  }

  init();
})();
