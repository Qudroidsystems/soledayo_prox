# SOLEDAYO ProX server — upload guide

The server keeps the church accounts, roles and programmes (and, next, the department inbox and chat).
It is a small PHP program for ordinary **shared hosting** (cPanel, Plesk…): PHP 8.0 or newer and a
MySQL / MariaDB database. Live presentation never depends on it — outputs, phones and the LED wall run
on the church network even when the internet is down.

## 1. Make a database (cPanel › MySQL Databases)
1. Create a database, e.g. `prox` (cPanel names it `youruser_prox`).
2. Create a database user with a strong password, e.g. `youruser_prox`.
3. Add the user to the database with **All privileges**.

## 2. Upload the files
1. In **File Manager**, inside `public_html`, create a folder `prox`.
2. Upload everything from this `server` folder into it (keep the folders `api`, `lib`, `data`).
3. Copy `config.sample.php` to `config.php` and edit it: the database name, user and password,
   and the church name. Keep `config.php` private — never send it to anyone.

## 3. Turn on HTTPS
Use the hosting's free SSL (cPanel › SSL/TLS Status or AutoSSL) so the address starts with `https://`.
Passwords then travel encrypted.

## 4. Create the super admin
Open `https://your-site/prox/install.php` in a browser, enter your name, email and a password.
It creates the tables, six starter roles (Lead Operator, Lyrics Operator, Pastor, Music Director,
Choir Member, Usher) and the super admin account. After that the page refuses to run again.

(You can also do this from ProX: **Church account › Church server**, type `your-site/prox`, and if the
server is new it offers to create the super admin.)

## 5. Sign in from ProX
Top bar › **Church account**: server `your-site/prox`, your email and password.
Then **People, roles and programmes…** to add people, make roles with any names, tick what each
role may do, and give roles — for every programme or for one (e.g. Youth Service), with optional dates.

## Check it works
`https://your-site/prox/api/index.php/health` should show `"ok": true`.

## Security notes
- Passwords are stored as bcrypt hashes; sign-ins are random tokens stored hashed, one per device.
- After 8 wrong passwords an account waits 15 minutes.
- Switching an account off, or setting a new password, signs that person out on every device.
- The last super admin cannot be removed or switched off.
- `config.php`, `lib/` and `data/` are blocked from the web by the `.htaccess` files — keep them uploaded.
