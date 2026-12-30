// Supabase browser client. Only the project URL and publishable key belong in this public file.
// All database access is protected by RLS in supabase/schema.sql.
(() => {
  const SUPABASE_URL = "https://mjorqmxmdhhjjgqpthiq.supabase.co";
  const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_2pXnm1_O8RFxwiThbKxmtA_X8z_IBIt";
  const byId = (id) => document.getElementById(id);

  const statusEl = byId("backendStatus");
  const authButton = byId("supabaseAuthBtn");
  const dialog = byId("supabaseAuthDialog");
  const closeButton = byId("supabaseAuthCloseBtn");
  const googleButton = byId("supabaseGoogleAuthBtn");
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
    if (!button.dataset.idleHtml) button.dataset.idleHtml = button.innerHTML;
    button.disabled = busy;
    if (busy) button.textContent = busyText;
    else button.innerHTML = button.dataset.idleHtml || normalText;
  }

  function setSession(session) {
    currentSession = session || null;
    const user = currentSession?.user || null;
    if (authButton) authButton.textContent = user ? "Account" : "Sign in";
    if (googleButton) googleButton.hidden = Boolean(user);
    if (signOutButton) signOutButton.hidden = !user;
    if (setPasswordButton) setPasswordButton.hidden = !user;
    if (emailInput) {
      if (user?.email) emailInput.value = user.email;
      emailInput.disabled = Boolean(user?.email);
    }
    if (passwordInput) passwordInput.autocomplete = user ? "new-password" : "current-password";
    if (user) {
      setMessage("Signed in as " + (user.email || "your Google account") + ". You can close this window. Tournament data is still local until the next sync step.");
    } else {
      setMessage("Continue with Google to sign in or create an account. Email/password is available as a fallback.");
    }
  }

  function showDialog() {
    if (dialog && !dialog.open && typeof dialog.showModal === "function") dialog.showModal();
  }

  function closeDialog() {
    if (dialog?.open) dialog.close();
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
    if (/provider is not enabled|unsupported provider|oauth provider.*disabled/i.test(raw)) {
      setMessage("Google sign-in is not enabled in Supabase yet. In Authentication → Sign In / Providers → Google, enable it and add the Google Web Client ID and Client Secret.", true);
    } else if (/email not confirmed/i.test(raw)) {
      setMessage("This email is not confirmed. Try Continue with Google, or use an already signed-in device to set a password.", true);
    } else if (/invalid login credentials/i.test(raw)) {
      setMessage("Email or password is incorrect. Check the details or use Continue with Google.", true);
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
      setMessage("Could not load the Supabase browser library. Refresh the page and try again.", true);
      return;
    }

    const client = window.supabase.createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
      auth: { autoRefreshToken: true, persistSession: true, detectSessionInUrl: true }
    });
    window.iplSupabase = client;

    if (statusEl) statusEl.textContent = "LOCAL DATA · AUTH READY";
    if (authButton) authButton.addEventListener("click", showDialog);
    if (closeButton) closeButton.addEventListener("click", closeDialog);
    if (dialog) {
      dialog.addEventListener("click", (event) => {
        if (event.target === dialog) closeDialog();
      });
    }

    if (googleButton) {
      googleButton.addEventListener("click", async () => {
        const result = await runButton(googleButton, "Opening Google…", "Continue with Google", () =>
          client.auth.signInWithOAuth({
            provider: "google",
            options: {
              redirectTo: window.location.origin + window.location.pathname,
              queryParams: { prompt: "select_account" }
            }
          })
        );
        // A successful browser OAuth call redirects to Google. If the redirect is blocked,
        // Supabase returns an error above and the dialog stays open for the user.
        if (result?.data?.url) setMessage("Redirecting to Google…");
      });
    }

    if (signInButton) {
      signInButton.addEventListener("click", async () => {
        const credentials = readCredentials();
        if (!credentials) return;
        const result = await runButton(signInButton, "Signing in…", "Sign in with password", () =>
          client.auth.signInWithPassword(credentials)
        );
        if (result?.data?.session) setSession(result.data.session);
      });
    }

    if (createButton) {
      createButton.addEventListener("click", async () => {
        const credentials = readCredentials();
        if (!credentials) return;
        const result = await runButton(createButton, "Creating account…", "Create account with email", () =>
          client.auth.signUp({
            email: credentials.email,
            password: credentials.password,
            options: { emailRedirectTo: window.location.origin + window.location.pathname }
          })
        );
        if (result?.data?.session) {
          setSession(result.data.session);
          setMessage("Account created and signed in.");
        } else if (result?.data?.user) {
          setMessage("Account created. Confirm your email to finish signing in.");
        }
      });
    }

    if (setPasswordButton) {
      setPasswordButton.addEventListener("click", async () => {
        if (!currentSession?.user) {
          setMessage("Sign in first, then set a password.", true);
          return;
        }
        const password = passwordInput?.value || "";
        if (password.length < 8) {
          setMessage("Enter a password with at least 8 characters.", true);
          passwordInput?.focus();
          return;
        }
        const result = await runButton(setPasswordButton, "Saving password…", "Set / update password on this device", () =>
          client.auth.updateUser({ password })
        );
        if (result?.data?.user) {
          if (passwordInput) passwordInput.value = "";
          setMessage("Password saved. You can sign in on another device with this email and password.");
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
        await runButton(magicButton, "Sending link…", "Send email sign-in link", () =>
          client.auth.signInWithOtp({
            email,
            options: { emailRedirectTo: window.location.origin + window.location.pathname }
          })
        );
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
    setMessage("Checking your Supabase session…");
  }

  init();
})();
