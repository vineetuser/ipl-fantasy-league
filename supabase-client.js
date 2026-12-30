// Clerk authentication + Supabase third-party-auth client.
// Publishable keys are intended for the browser. Never put Clerk Secret or Supabase service_role keys here.
(() => {
  "use strict";

  const CLERK_PUBLISHABLE_KEY = "pk_test_d2lsbGluZy1sbGFtYS05Nzg0LmNsZXJrLmFjY291bnRzLmRldiQ";
  const CLERK_FRONTEND_API = "willing-llama-9784.clerk.accounts.dev";
  const SUPABASE_URL = "https://mjorqmxmdhhjjgqpthiq.supabase.co";
  const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_2pXnm1_O8RFxwiThbKxmtA_X8z_IBIt";

  const byId = (id) => document.getElementById(id);
  const statusEl = byId("backendStatus");
  const authButton = byId("supabaseAuthBtn");
  const userButtonMount = byId("clerkUserButton");
  const dialog = byId("supabaseAuthDialog");
  const closeButton = byId("supabaseAuthCloseBtn");
  const signInMount = byId("clerkSignInMount");
  const authMessage = byId("clerkAuthMessage");

  let clerkInstance = null;
  let supabaseClient = null;
  let signInMounted = false;
  let userButtonMounted = false;

  function setMessage(message, isError = false) {
    if (!authMessage) return;
    authMessage.textContent = message;
    authMessage.style.color = isError ? "#ff9a94" : "#9aa6b6";
  }

  function closeDialog() {
    if (dialog?.open) dialog.close();
  }

  function mountSignInIfNeeded() {
    if (!signInMount || signInMounted || !clerkInstance) return;
    const appUrl = window.location.origin + window.location.pathname;
    clerkInstance.mountSignIn(signInMount, {
      routing: "hash",
      withSignUp: true,
      oauthFlow: "redirect",
      forceRedirectUrl: appUrl,
      signUpForceRedirectUrl: appUrl,
      signUpFallbackRedirectUrl: appUrl
    });
    signInMounted = true;
  }

  function showDialog() {
    if (!dialog) return;
    if (!clerkInstance) {
      setMessage("Sign-in is still loading. Please try again in a moment.");
      return;
    }
    if (!dialog.open) dialog.showModal();
    try {
      mountSignInIfNeeded();
    } catch (error) {
      console.error("[Dugout Clerk UI]", error);
      setMessage(error?.message || "Could not render the Clerk sign-in form.", true);
    }
  }

  function loadScript(src, attributes = {}) {
    return new Promise((resolve, reject) => {
      const existing = Array.from(document.scripts).find((script) => script.src === src);
      if (existing?.dataset.loaded === "true") return resolve();
      const script = existing || document.createElement("script");
      const finish = () => {
        script.dataset.loaded = "true";
        resolve();
      };
      const fail = () => reject(new Error("Could not load authentication library: " + src));
      script.addEventListener("load", finish, { once: true });
      script.addEventListener("error", fail, { once: true });
      script.async = true;
      script.crossOrigin = "anonymous";
      Object.entries(attributes).forEach(([key, value]) => script.setAttribute(key, value));
      if (!existing) {
        script.src = src;
        document.head.appendChild(script);
      }
    });
  }

  function buildSupabaseClient() {
    if (!window.supabase || typeof window.supabase.createClient !== "function") {
      throw new Error("Supabase JavaScript SDK did not load.");
    }

    // Supabase sends the current Clerk session JWT on requests.
    // This is the native third-party-auth integration; no JWT secret/template is used.
    supabaseClient = window.supabase.createClient(
      SUPABASE_URL,
      SUPABASE_PUBLISHABLE_KEY,
      {
        accessToken: async () => {
          const session = clerkInstance?.session;
          if (!session) return null;
          return await session.getToken();
        }
      }
    );

    window.iplSupabase = supabaseClient;
  }

  function syncAuthState(resources = {}) {
    const user = typeof resources.user !== "undefined" ? resources.user : clerkInstance?.user;
    const session = typeof resources.session !== "undefined" ? resources.session : clerkInstance?.session;
    const signedIn = Boolean(user && session);

    if (signedIn) {
      if (authButton) authButton.hidden = true;
      if (userButtonMount) {
        userButtonMount.hidden = false;
        if (!userButtonMounted) {
          clerkInstance.mountUserButton(userButtonMount);
          userButtonMounted = true;
        }
      }
      if (statusEl) statusEl.innerHTML = '<i></i> CLERK SIGNED IN · DATA LOCAL';
      if (dialog?.open) closeDialog();
    } else {
      if (authButton) {
        authButton.hidden = false;
        authButton.disabled = false;
        authButton.textContent = "Sign in / Sign up";
      }
      if (userButtonMount) {
        if (userButtonMounted) {
          clerkInstance.unmountUserButton(userButtonMount);
          userButtonMounted = false;
        }
        userButtonMount.replaceChildren();
        userButtonMount.hidden = true;
      }
      if (statusEl) statusEl.innerHTML = '<i></i> CLERK READY · DATA LOCAL';
    }
  }

  async function initializeClerk() {
    // Clerk's official vanilla-JavaScript CDN install uses its UI bundle plus ClerkJS v6.
    await loadScript(
      "https://" + CLERK_FRONTEND_API + "/npm/@clerk/ui@1/dist/ui.browser.js"
    );
    await loadScript(
      "https://" + CLERK_FRONTEND_API + "/npm/@clerk/clerk-js@6/dist/clerk.browser.js",
      { "data-clerk-publishable-key": CLERK_PUBLISHABLE_KEY }
    );

    if (!window.Clerk || typeof window.Clerk.load !== "function") {
      throw new Error("ClerkJS loaded, but its browser client was not initialized.");
    }

    clerkInstance = window.Clerk;
    window.iplClerk = clerkInstance;

    await clerkInstance.load({
      ui: { ClerkUI: window.__internal_ClerkUICtor },
      appearance: {
        variables: {
          colorPrimary: "#c4f36b",
          colorBackground: "#151a23",
          colorForeground: "#f2f4f7",
          colorInputBackground: "#0f141c",
          colorInputText: "#f2f4f7",
          colorText: "#f2f4f7",
          colorTextSecondary: "#9aa6b6",
          borderRadius: "10px"
        },
        options: {
          socialButtonsPlacement: "top",
          socialButtonsVariant: "blockButton"
        }
      }
    });

    clerkInstance.addListener((resources) => syncAuthState(resources));
    syncAuthState({ user: clerkInstance.user, session: clerkInstance.session });

    if (authButton) {
      authButton.disabled = false;
      authButton.addEventListener("click", showDialog);
    }
    if (closeButton) closeButton.addEventListener("click", closeDialog);
    if (dialog) {
      dialog.addEventListener("click", (event) => {
        if (event.target === dialog) closeDialog();
      });
    }

    setMessage("Use Google or another enabled sign-in method. Your Clerk identity will be passed to Supabase for authenticated database requests.");
  }

  async function init() {
    if (authButton) authButton.disabled = true;
    if (statusEl) statusEl.innerHTML = '<i></i> LOADING CLERK…';

    try {
      buildSupabaseClient();
      await initializeClerk();
    } catch (error) {
      console.error("[Dugout auth]", error);
      if (statusEl) statusEl.innerHTML = '<i></i> AUTH SETUP NEEDED';
      if (authButton) {
        authButton.disabled = false;
        authButton.addEventListener("click", () => {
          if (dialog && !dialog.open) dialog.showModal();
        }, { once: true });
      }
      setMessage(
        (error?.message || "Could not initialize Clerk.") +
        " Check that Clerk's Supabase integration and Google connection are enabled.",
        true
      );
      if (signInMount) signInMount.innerHTML =
        '<div class="clerk-loading">Authentication could not load. Check Clerk domain, provider setup and browser console, then refresh.</div>';
    }
  }

  init();
})();
