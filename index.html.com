<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Kigali Taxi Assistant</title>

<style>
* { box-sizing: border-box; }

body {
  font-family: Arial, sans-serif;
  margin: 0;
  padding: 20px 12px;
  background: #f1f4f8;
  color: #222;
}

.app {
  max-width: 500px;
  margin: auto;
  background: white;
  padding: 24px 18px;
  border-radius: 18px;
  box-shadow: 0 3px 15px #0002;
}

h1 { color: #55318a; }
p { color: #555; }

select, input {
  width: 100%;
  padding: 13px;
  margin: 8px 0;
  border: 1px solid #ccc;
  border-radius: 9px;
  font-size: 16px;
}

button {
  width: 100%;
  padding: 14px;
  margin: 8px 0;
  border: none;
  border-radius: 10px;
  font-size: 16px;
  cursor: pointer;
}

.driver { background: #68419b; color: white; }
.passenger { background: #f2b632; color: black; }
.submit { background: #16834a; color: white; }
.google { background: #4285F4; color: white; }
.phone { background: #16834a; color: white; }
.back { background: #e8e8e8; }

.page { display: none; }
.active { display: block; }

.result {
  background: #eef7f0;
  padding: 15px;
  border-radius: 10px;
  margin-top: 12px;
}

small { color: #666; }
#recaptcha-container { margin: 12px 0; }
#authStatus {
  background: #eef7f0;
  padding: 12px;
  border-radius: 9px;
  overflow-wrap: anywhere;
}
</style>
</head>

<body>

<div class="app">

<h1>🏍️ Kigali Taxi Assistant</h1>
<p id="welcome">Welcome! Your Kigali transport assistant.</p>

<label>Choose language</label>
<select id="language" onchange="changeLanguage()">
  <option value="en">English</option>
  <option value="rw">Kinyarwanda</option>
  <option value="fr">Français</option>
</select>

<!-- AUTHENTICATION -->
<div id="authSection">

<h3 id="loginTitle">Sign in to your account</h3>

<div id="authStatus">You are not signed in.</div>

<button class="google" onclick="googleLogin()">
  Continue with Google
</button>

<h3>📱 Phone Authentication</h3>

<input id="loginPhone" type="tel"
placeholder="Phone number, e.g. +2507XXXXXXXX">

<div id="recaptcha-container"></div>

<button class="phone" onclick="sendOTP()" id="sendOTPButton">
  Send verification code
</button>

<input id="otpCode" type="text"
placeholder="Enter SMS verification code"
autocomplete="one-time-code">

<button class="submit" onclick="verifyOTP()" id="verifyButton">
  Verify code
</button>

<button class="back" onclick="logout()" id="logoutButton"
style="display:none">
  Sign out
</button>

<div id="authMessage"></div>
</div>

<hr>

<!-- HOME -->
<div id="home" class="page active">

<h3 id="choose">Who are you?</h3>

<button class="driver" onclick="showPage('driver')" id="driverButton">
I am a Driver
</button>

<button class="passenger" onclick="showPage('passenger')" id="passengerButton">
I need a Taxi
</button>

</div>


<!-- DRIVER -->
<div id="driver" class="page">

  <h2 id="driverTitle">🏍️ Driver Registration</h2>

  <p id="driverInfo">Enter your details to register as a driver.</p>

  <input id="driverName" placeholder="Full name">
  <input id="driverPhone" type="tel" placeholder="Phone number">
  <input id="plate" placeholder="Motorcycle plate number">

  <button class="submit" onclick="registerDriver()" id="register">
    Register as Driver
  </button>

  <button class="back" onclick="showPage('home')" id="back1">
    Back
  </button>

  <div id="driverResult"></div>

  <hr>

  <h3>🚕 Available Taxi Requests</h3>

  <p>New requests from passengers will appear here.</p>

  <div id="rideRequestsList">
    Waiting for taxi requests...
  </div>

</div>


<!-- PASSENGER -->
<div id="passenger" class="page">

  <h2 id="passengerTitle">🚕 Request a Taxi</h2>

  <input id="pickup" placeholder="Pickup location">
  <input id="destination" placeholder="Destination">
  <input id="passengerPhone" type="tel" placeholder="Phone number">

  <label id="distanceLabel">Estimated distance (km)</label>

  <input id="distance" type="number" min="1" max="100"
    placeholder="Distance in km">

  <button class="submit" onclick="calculateFare()" id="estimate">
    Estimate Fare
  </button>

  <div id="fareResult"></div>

  <button class="submit" onclick="requestTaxi()" id="requestTaxiButton">
    Request Taxi
  </button>

  <div id="rideMessage"></div>

  <button class="back" onclick="showPage('home')" id="back2">
    Back
  </button>

</div>


<script type="module">

import { initializeApp }
from "https://www.gstatic.com/firebasejs/13.4.0/firebase-app.js";

import {
  getDatabase,
  ref,
  set,
  push,
  update,
  onValue,
  serverTimestamp
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-database.js";

import {
  getAuth,
  GoogleAuthProvider,
  signInWithPopup,
  signInWithPhoneNumber,
  RecaptchaVerifier,
  onAuthStateChanged,
  signOut
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-auth.js";

// FIREBASE CONFIGURATION

const firebaseConfig = {
  apiKey: "AIzaSyD-leH3FGAIffjZbmcnQet76NezVz3-Mdo",
  authDomain: "kigali-taxi-assistant.firebaseapp.com",
  databaseURL: "https://kigali-taxi-assistant-default-rtdb.europe-west1.firebasedatabase.app",
  projectId: "kigali-taxi-assistant",
  storageBucket: "kigali-taxi-assistant.firebasestorage.app",
  messagingSenderId: "105945426462",
  appId: "1:105945426462:web:9ba7a749770a989f4f9c0f"
};

// INITIALIZE FIREBASE

const app = initializeApp(firebaseConfig);
const database = getDatabase(app);
const auth = getAuth(app);

const googleProvider = new GoogleAuthProvider();

let confirmationResult = null;
let recaptchaVerifier = null;
let currentUser = null;

// TRANSLATIONS

const translations = {

en: {
welcome:"Welcome! Your Kigali transport assistant.",
choose:"Who are you?",
driver:"I am a Driver",
passenger:"I need a Taxi",
driverTitle:"🏍️ Driver Registration",
driverInfo:"Enter your details to register as a driver.",
name:"Full name",
phone:"Phone number",
plate:"Motorcycle plate number",
register:"Register as Driver",
passengerTitle:"🚕 Request a Taxi",
pickup:"Pickup location",
destination:"Destination",
distance:"Estimated distance (km)",
estimate:"Estimate Fare",
back:"Back",
required:"Please fill in all required fields.",
registered:"Driver registration saved online successfully!",
fare:"Estimated fare",
notice:"This is an approximate estimate, not a confirmed taxi price.",
login:"Sign in to your account",
notLogged:"You are not signed in.",
logged:"Signed in successfully.",
authRequired:"Please sign in first.",
error:"Something went wrong. Please try again."
},

rw: {
welcome:"Murakaza neza! Umufasha wawe mu ngendo i Kigali.",
choose:"Uri muntu ki?",
driver:"Ndi umumotari",
passenger:"Nkeneye moto",
driverTitle:"🏍️ Kwiyandikisha k'Umumotari",
driverInfo:"Andika amakuru yawe kugira ngo wiyandikishe.",
name:"Amazina yawe",
phone:"Nimero ya telefone",
plate:"Nimero ya plaque ya moto",
register:"Iyandikishe",
passengerTitle:"🚕 Gusaba Moto",
pickup:"Aho uva",
destination:"Aho ujya",
distance:"Intera y'urugendo (km)",
estimate:"Gerageza ikiguzi",
back:"Subira inyuma",
required:"Uzuza ahantu hose hasabwa.",
registered:"Kwiyandikisha kwawe kwabitswe kuri internet!",
fare:"Ikiguzi giteganyijwe",
notice:"Iki ni ikiguzi cy'igereranya, si igiciro cyemejwe.",
login:"Injira muri konti yawe",
notLogged:"Ntabwo urinjira muri konti.",
logged:"Winjiye neza.",
authRequired:"Banza winjire muri konti.",
error:"Habaye ikibazo. Ongera ugerageze."
},

fr: {
welcome:"Bienvenue dans votre assistant de transport à Kigali.",
choose:"Qui êtes-vous ?",
driver:"Je suis chauffeur",
passenger:"Je cherche un taxi",
driverTitle:"🏍️ Inscription du chauffeur",
driverInfo:"Entrez vos informations pour vous inscrire.",
name:"Nom complet",
phone:"Numéro de téléphone",
plate:"Plaque de la moto",
register:"S'inscrire",
passengerTitle:"🚕 Demander un taxi",
pickup:"Lieu de départ",
destination:"Destination",
distance:"Distance estimée (km)",
estimate:"Estimer le tarif",
back:"Retour",
required:"Veuillez remplir tous les champs obligatoires.",
registered:"Inscription du chauffeur enregistrée en ligne !",
fare:"Tarif estimé",
notice:"Ceci est une estimation, pas un tarif confirmé.",
login:"Connectez-vous à votre compte",
notLogged:"Vous n'êtes pas connecté.",
logged:"Connexion réussie.",
authRequired:"Veuillez d'abord vous connecter.",
error:"Une erreur est survenue. Réessayez."
}

};

function currentTranslation() {
  return translations[document.getElementById("language").value];
}

// LANGUAGE

window.changeLanguage = function() {

  const t = currentTranslation();

  const setText = (id, value) => {
    document.getElementById(id).textContent = value;
  };

  setText("welcome",t.welcome);
  setText("choose",t.choose);
  setText("driverButton",t.driver);
  setText("passengerButton",t.passenger);
  setText("driverTitle",t.driverTitle);
  setText("driverInfo",t.driverInfo);
  setText("register",t.register);
  setText("passengerTitle",t.passengerTitle);
  setText("distanceLabel",t.distance);
  setText("estimate",t.estimate);
  setText("back1",t.back);
  setText("back2",t.back);
  setText("loginTitle",t.login);

  document.getElementById("driverName").placeholder=t.name;
  document.getElementById("driverPhone").placeholder=t.phone;
  document.getElementById("plate").placeholder=t.plate;
  document.getElementById("pickup").placeholder=t.pickup;
  document.getElementById("destination").placeholder=t.destination;
  document.getElementById("passengerPhone").placeholder=t.phone;
  document.getElementById("distance").placeholder=t.distance;

};

// NAVIGATION

window.showPage = function(id) {

  document.querySelectorAll(".page").forEach(p =>
    p.classList.remove("active")
  );

  document.getElementById(id).classList.add("active");

};

// AUTH STATUS

onAuthStateChanged(auth, (user) => {

  currentUser = user;

  const status = document.getElementById("authStatus");
  const logoutButton = document.getElementById("logoutButton");

  if(user) {

    status.textContent =
      "Signed in: " + (user.displayName || user.phoneNumber || user.email);

    logoutButton.style.display = "block";

  } else {

    status.textContent = currentTranslation().notLogged;
    logoutButton.style.display = "none";

  }

});

// GOOGLE LOGIN

window.googleLogin = async function() {

  const message = document.getElementById("authMessage");

  try {

    const result = await signInWithPopup(auth, googleProvider);

    message.textContent =
      "Welcome " + (result.user.displayName || result.user.email);

  } catch(error) {

    console.error(error);
    message.textContent = error.message;

  }

};

// PHONE RECAPTCHA

async function prepareRecaptcha() {

  if(recaptchaVerifier) {
    return;
  }

  recaptchaVerifier = new RecaptchaVerifier(
    auth,
    "recaptcha-container",
    {
      size: "normal",
      callback: () => {
        console.log("reCAPTCHA verified");
      }
    }
  );

  await recaptchaVerifier.render();

}

// SEND OTP

window.sendOTP = async function() {

  const phone = document.getElementById("loginPhone").value.trim();
  const message = document.getElementById("authMessage");

  if(!/^\+[1-9]\d{7,14}$/.test(phone)) {
    message.textContent =
      "Enter a valid international number, e.g. +2507XXXXXXXX";
    return;
  }

  try {

    await prepareRecaptcha();

    confirmationResult = await signInWithPhoneNumber(
      auth,
      phone,
      recaptchaVerifier
    );

    message.textContent =
      "Verification code sent. Check your SMS.";

  } catch(error) {

    console.error(error);

    message.textContent = error.message;

    if(recaptchaVerifier) {
      recaptchaVerifier.clear();
      recaptchaVerifier = null;
    }

  }

};

// VERIFY OTP

window.verifyOTP = async function() {

  const code = document.getElementById("otpCode").value.trim();
  const message = document.getElementById("authMessage");

  if(!confirmationResult) {
    message.textContent = "Please request a verification code first.";
    return;
  }

  if(!code) {
    message.textContent = "Enter the SMS verification code.";
    return;
  }

  try {

    await confirmationResult.confirm(code);

    confirmationResult = null;

    message.textContent = "Phone number verified successfully!";

  } catch(error) {

    console.error(error);
    message.textContent = error.message;

  }

};

// LOGOUT

window.logout = async function() {

  try {

    await signOut(auth);

    document.getElementById("authMessage").textContent =
      "You have signed out.";

  } catch(error) {

    console.error(error);

  }

};

// DRIVER REGISTRATION - ONLINE

window.registerDriver = async function() {

  const t = currentTranslation();

  const name = document.getElementById("driverName").value.trim();
  const phone = document.getElementById("driverPhone").value.trim();
  const plate = document.getElementById("plate").value.trim();

  const result = document.getElementById("driverResult");

  if(!name || !phone || !plate) {
    alert(t.required);
    return;
  }

  if(!auth.currentUser) {
    result.textContent = t.authRequired;
    return;
  }

  try {

    const user = auth.currentUser;

    await set(ref(database, "drivers/" + user.uid), {

      name: name,
      phone: phone,
      motorcyclePlate: plate,
      email: user.email || null,
      authenticationPhone: user.phoneNumber || null,
      uid: user.uid,
      registeredAt: serverTimestamp()

    });

    result.textContent = t.registered;

  } catch(error) {

    console.error(error);
    result.textContent = t.error + " " + error.message;

  }

};

window.requestTaxi = async function() {
  const pickup = document.getElementById("pickup").value.trim();
  const destination = document.getElementById("destination").value.trim();
  const phone = document.getElementById("passengerPhone").value.trim();
  const km = Number(document.getElementById("distance").value);
  const message = document.getElementById("rideMessage");

  if (!auth.currentUser) {
    message.textContent = "Please sign in first.";
    return;
  }

  if (!pickup || !destination || !phone || !km || km <= 0 || km > 100) {
    message.textContent = "Please fill in all fields correctly.";
    return;
  }

  try {
    const fare = 1000 + (km * 500);
    const requestRef = push(ref(database, "rideRequests"));

    await set(requestRef, {
      passengerUid: auth.currentUser.uid,
      pickup: pickup,
      destination: destination,
      phone: phone,
      distanceKm: km,
      estimatedFare: Math.round(fare),
      status: "pending",
      createdAt: serverTimestamp()
    });

    message.textContent = "Taxi request sent successfully!";
  } catch (error) {
    console.error(error);
    message.textContent = "Request failed: " + error.message;
  }
};

let stopDriverCheck = null;
let stopRideRequests = null;

// SHOW REQUESTS TO REGISTERED DRIVERS

onAuthStateChanged(auth, (user) => {
  if (stopDriverCheck) stopDriverCheck();
  if (stopRideRequests) stopRideRequests();

  stopDriverCheck = null;
  stopRideRequests = null;

  const list = document.getElementById("rideRequestsList");

  if (!user) {
    list.textContent = "Please sign in first.";
    return;
  }

  stopDriverCheck = onValue(
    ref(database, "drivers/" + user.uid),
    (driverSnapshot) => {

      if (stopRideRequests) {
        stopRideRequests();
        stopRideRequests = null;
      }

      if (!driverSnapshot.exists()) {
        list.textContent = "Register as a driver first.";
        return;
      }

      stopRideRequests = onValue(
        ref(database, "rideRequests"),
        (snapshot) => {
          list.replaceChildren();

          if (!snapshot.exists()) {
            list.textContent = "No taxi requests yet.";
            return;
          }

          let found = false;

          snapshot.forEach((child) => {
            const ride = child.val();

            if (ride.status !== "pending") return;

            found = true;

            const card = document.createElement("div");
            card.className = "result";

            const details = document.createElement("p");
            details.textContent =
              "From: " + ride.pickup +
              " | To: " + ride.destination +
              " | Phone: " + ride.phone +
              " | Distance: " + ride.distanceKm + " km" +
              " | Fare: " + ride.estimatedFare + " RWF";

            const button = document.createElement("button");
            button.className = "submit";
            button.textContent = "Accept Trip";
            button.onclick = () => acceptRide(child.key);

            card.append(details, button);
            list.appendChild(card);
          });

          if (!found) {
            list.textContent = "No pending taxi requests.";
          }
        },
        (error) => {
          list.textContent = "Error: " + error.message;
        }
      );
    }
  );
});


// ACCEPT A TAXI REQUEST

window.acceptRide = async function(requestId) {
  if (!auth.currentUser) return;

  try {
    await update(
      ref(database, "rideRequests/" + requestId),
      {
        status: "accepted",
        driverUid: auth.currentUser.uid,
        acceptedAt: serverTimestamp()
      }
    );

    alert("Trip accepted successfully!");
  } catch (error) {
    console.error(error);
    alert("Could not accept trip: " + error.message);
  }
};

// FARE CALCULATOR

window.calculateFare = function() {

  const t = currentTranslation();

  const pickup = document.getElementById("pickup").value.trim();
  const destination = document.getElementById("destination").value.trim();
  const phone = document.getElementById("passengerPhone").value.trim();
  const km = Number(document.getElementById("distance").value);

  if(!pickup || !destination || !phone ||
     !km || km <= 0 || km > 100) {

    alert(t.required);
    return;

  }

  const fare = 1000 + (km * 500);

  document.getElementById("fareResult").innerHTML =
    '<div class="result"><h3>' +
    t.fare + ': ' +
    Math.round(fare).toLocaleString() +
    ' RWF</h3><p>' + t.notice + '</p></div>';

};

console.log("Kigali Taxi Assistant Firebase initialized.");

</script>

</body>
  </html>
