const page = (title, body) => `<!doctype html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex"><title>${title}</title>
<style>
:root { color-scheme: light dark; --text: #1d2233; --muted: #5d6478; --back: #fbfaf7; --accent: #1f2a4d; --on: #fff; }
@media (prefers-color-scheme: dark) { :root { --text: #ececf1; --muted: #a5abbd; --back: #12162a; --accent: #e3bd6b; --on: #12162a; } }
body { margin: 0; background: var(--back); color: var(--text); font: 17px/1.55 -apple-system, system-ui, sans-serif; }
main { max-width: 38rem; margin: 0 auto; padding: 3rem 1.25rem 4rem; }
h1 { font-size: 1.7rem; line-height: 1.2; } h2 { font-size: 1.15rem; margin-top: 2rem; }
p.muted { color: var(--muted); font-size: .95rem; }
a { color: inherit; } a.button { display: inline-block; background: var(--accent); color: var(--on); padding: .8rem 1.4rem; border-radius: .8rem; text-decoration: none; font-weight: 600; }
.code { font: 600 1.8rem/1 ui-monospace, monospace; letter-spacing: .15em; margin: 1.5rem 0; }
</style></head><body><main>${body}</main></body></html>`;

export const home = () => page('MiMemento', `<h1>MiMemento</h1>
<p>Una app de iPhone para llevar la cuenta de lo que ves y lo que lees.</p>
<p><a href="/privacidad">Política de privacidad</a></p>`);

export const notFound = () => page('No está', '<h1>Esta página no existe</h1><p><a href="/">Volver al inicio</a></p>');

export const invite = (code) => page('Invitación a MiMemento', `<h1>Te invitan a compartir «Nosotros» en MiMemento</h1>
<p>Una lista de pendientes para los dos, lo que veáis juntos y los libros que tenéis en común. Cada uno sigue con su biblioteca.</p>
<p><a class="button" href="mimemento://i/${code}">Abrir en MiMemento</a></p>
<p>Si el botón no hace nada, abre la app y ve a Estadísticas, el engranaje de Ajustes, Cuenta y pareja, «Tengo un código». Es este:</p>
<p class="code">${code}</p>
<p class="muted">Hace falta tener la app instalada. La invitación sirve para una sola persona y caduca a los 7 días.</p>`);

export const privacy = (contact) => page('Privacidad en MiMemento', `<h1>Política de privacidad</h1>
<p class="muted">Última actualización: 2 de enero de 2027</p>
<p>MiMemento funciona sin cuenta. Mientras no crees una, tu biblioteca se guarda solo en tu iPhone y no llega a nuestro servidor.</p>
<h2>Si creas una cuenta</h2>
<p>Entras con Apple. Guardamos un identificador que Apple crea para esta app y el nombre que elijas. No pedimos ni guardamos tu correo.</p>
<h2>Si te vinculas con tu pareja</h2>
<p>Guardamos lo necesario para que lo veáis los dos:</p>
<ul>
<li>la lista de pendientes común y lo que marcáis como visto juntos, con la fecha;</li>
<li>la nota que cada uno le pone a lo que habéis visto juntos;</li>
<li>si dejas activado «Compartir mis libros», los que estás leyendo, con la página, y los que has terminado, con la nota.</li>
</ul>
<h2>Si creas un @usuario para tus amigos</h2>
<p>Es opcional y aparte de la cuenta. Quien tenga también un @usuario puede encontrarte por él o por tu nombre, y ve solo esas dos cosas. Para ver algo más te lo tiene que pedir y tú aceptarlo. Guardamos:</p>
<ul>
<li>tu @usuario, a quién sigues, quién te sigue, las solicitudes sin contestar y a quién bloqueas;</li>
<li>de lo que has terminado, la ficha (título, autoría, año y portada) y tu nota. Eliges si compartes los libros, las pelis, series y teatro, las dos cosas o ninguna.</li>
</ul>
<p>Lo que has terminado solo se guarda mientras te siga alguien a quien hayas aceptado, y solo lo ven esas personas. Si dejas de compartir algo o te quedas sin seguidores, se borra.</p>
<p>En ningún caso salen del iPhone tus reseñas ni lo abandonado. Tus pendientes, lo que tienes a medias y las fechas no los ven tus amigos.</p>
<h2>Dónde está y quién lo ve</h2>
<p>En un servidor de Amazon Web Services en España, con la conexión cifrada. Lo que compartes en «Nosotros» lo ve tu pareja, y lo que compartes con tus amigos, quienes hayas aceptado. No vendemos datos, no hay publicidad y no usamos herramientas de seguimiento. El servidor apunta temporalmente las direcciones IP de las conexiones por seguridad.</p>
<h2>Otros servicios</h2>
<p>Para buscar títulos y portadas, la app consulta directamente a TMDB, Open Library y Apple Books. Si importas de Goodreads, abres su web dentro de la app.</p>
<h2>Borrar tus datos</h2>
<p>Al desvincular a tu pareja se borra lo que compartíais. Al quitar tu perfil de Amigos se borran tu @usuario, tus seguidores, a quién sigues y lo que compartías con ellos. Con «Eliminar cuenta», en Ajustes, se borra todo lo anterior, además de tu cuenta y tu nombre. Se borra en el momento, y de las copias de seguridad desaparece en 14 días como mucho. Tu biblioteca se queda en tu iPhone.</p>
${contact ? `<h2>Contacto</h2><p>Para preguntar por tus datos o ejercer tus derechos: <a href="mailto:${contact}">${contact}</a>.</p>` : ''}`);
