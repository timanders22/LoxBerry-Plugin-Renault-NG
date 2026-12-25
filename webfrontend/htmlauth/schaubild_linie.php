<?php
/** Schaubild der Linie: was gezeigt und bedient wird. Zeichnen, Pruefen und Senden macht schaubild.php. */
require_once __DIR__ . '/rn_lib.php';
if (PHP_SAPI !== 'cli' && realpath((string) $_SERVER['SCRIPT_FILENAME']) === realpath(__FILE__)) { http_response_code(403); exit; }

if (!function_exists('rn_schaubild')) {

/** Eine gespeicherte Zahl oder null. */
function rn_schaubild_zahl(array $f, $k)
{
    return isset($f[$k]) && is_numeric($f[$k]) && is_finite((float) $f[$k]) ? $f[$k] + 0 : null;
}

/** 1, 0 oder null (keine Angabe). */
function rn_schaubild_ja(array $f, $k)
{
    $w = rn_schaubild_zahl($f, $k);
    return $w === null || ($w != 0 && $w != 1) ? null : (int) $w;
}

function rn_schaubild_mit($wert, $einheit, $stellen = 0)
{
    return schaubild_mit($wert, array('einheit' => $einheit, 'stellen' => $stellen), array('t' => 'rn_t'));
}

function rn_schaubild_uhr($ts)
{
    return date(date('Ymd', $ts) === date('Ymd') ? 'H:i' : 'd.m. H:i', $ts);
}

/** Letzter gelungener Abruf eines Fahrzeugs als Zeitstempel, oder null. */
function rn_schaubild_zeit(array $s)
{
    $d = preg_match('/^[0-9]{12}\z/', (string) $s[25]) ? date_create_from_format('!YmdHi', (string) $s[25]) : false;
    return $d ? date_timestamp_get($d) : null;
}

function rn_schaubild_stand()
{
    $z = array();
    foreach (rn_fahrzeuge(rn_config_read(false)) as $f) { $z[] = (int) rn_schaubild_zeit(rn_hf_session($f)); }
    return $z && max($z) > 0 ? max($z) : null;
}

function rn_schaubild_takt(array $c) { return 60 * max(1, (int) $c['cron_ncs']); }

/** Die Fahrzeuge in einheitlicher Form, Schluessel = Nummer. Tueren, Fenster und Schloesser fragt das Plugin nicht ab. */
function rn_schaubild_fahrzeuge(array $c)
{
    $aus = array();
    $leer = array('vl' => null, 'vr' => null, 'hl' => null, 'hr' => null, 'haube' => null, 'klappe' => null);
    foreach (rn_fahrzeuge($c) as $f) {
        $s = rn_hf_session($f);
        $stand = rn_schaubild_zeit($s);
        if ($stand === null) { continue; }
        $z = function ($k) use ($s) { return rn_schaubild_zahl($s, $k); };
        $laedt = $z(10) === null ? null : (abs($z(10) - 1) < 0.001 ? 1 : 0);
        $soc = $z(12) !== null && $z(12) >= 0 && $z(12) <= 100 ? $z(12) : null;
        $ab = $z(30) !== null && $z(30) > 0 ? (int) $z(30) : $stand;
        $klima = array('on' => 1, 'off' => 0);
        $mehr = array();
        if ($z(27) !== null) { $mehr[] = array(rn_t('BILD.W_INNEN'), rn_schaubild_mit($z(27), '°C', 1)); }
        $aus[(int) $f['nr']] = array(
            'name' => (string) $f['name'], 'modell' => '', 'ok' => !rn_keine_daten_aktiv($f) && !rn_datenschutz_aktiv($f), 'erreichbar' => null,
            'soc' => $soc, 'tank' => null, 'grenze' => rn_schaubild_zahl($c, 'soc_target'), 'reichweite' => $z(14), 'reichweite_gesamt' => null,
            'laedt' => $laedt, 'leistung' => $z(16), 'fertig' => $z(15) !== null && $z(15) > 0 ? $ab + 60 * (int) $z(15) : null,
            'klima' => isset($klima[$s[31]]) ? $klima[$s[31]] : null, 'zieltemp' => null, 'aussen' => $z(28), 'km' => $z(7),
            'fahrzeug' => rn_schaubild_oben($leer, $leer, null, rn_schaubild_ja($s, 11), $laedt), 'weitere' => '', 'mehr' => $mehr,
            'plan' => $s[24] === 'schedule_mode' ? 1 : ($s[24] === 'always_charging' ? 0 : null), 'vin' => (string) $f['vin']);
    }
    return $aus;
}

/** Der Ladestand aus der Aufzeichnung (database.csv); sie haelt nur Aenderungen fest. */
function rn_schaubild_verlauf($nr)
{
    $f = rn_fahrzeug($nr, rn_config_read(false));
    $h = $f && is_file($f['csv']) ? @fopen($f['csv'], 'rb') : false;
    if (!$h) { return array(); }
    $ab = max(0, (int) filesize($f['csv']) - 524288);
    fseek($h, $ab);
    $zeilen = explode("\n", (string) stream_get_contents($h));
    fclose($h);
    if ($ab > 0) { array_shift($zeilen); }
    $tz = timezone_open('Europe/Berlin');
    $von = strtotime('today -6 days');
    $p = array();
    foreach ($zeilen as $x) {
        $x = explode(';', $x);
        if (count($x) < 6 || !is_numeric($x[3]) || $x[3] < 0 || $x[3] > 100) { continue; }
        $d = date_create_from_format('!d.m.Y H:i', trim($x[0]) . ' ' . trim($x[1]), $tz);
        $t = $d ? date_timestamp_get($d) : 0;
        if ($t >= $von && $t <= time()) { $p[$t] = array($t, $x[3] + 0); }
    }
    ksort($p);
    return array_values($p);
}

function rn_schaubild_hinweis(array $c)
{
    $h = array();
    foreach (rn_fahrzeuge($c) as $f) {
        if (rn_keine_daten_aktiv($f)) { $h[] = $f['name'] . ': ' . sprintf(rn_t('TEXT.KEINE_DATEN_HINWEIS'), RN_KD_TAKT_MIN); }
        if (rn_datenschutz_aktiv($f)) { $h[] = $f['name'] . ': ' . rn_t('TEXT.DATENSCHUTZ_HINWEIS'); }
    }
    return implode(' ', $h);
}

/** Die waagerechten Linien im Verlauf: Ladeziel und Meldeschwelle gelten fuer alle Fahrzeuge. */
function rn_schaubild_linien(array $c)
{
    $l = array(array('name' => rn_t('BILD.SCHWELLE'), 'wert' => (int) $c['bl_schwelle'], 'art' => 'warn', 'regler' => 'bl_schwelle'));
    if (is_numeric($c['soc_target'])) { $l[] = array('name' => rn_t('BILD.GRENZE'), 'wert' => (int) $c['soc_target'], 'art' => 'plan', 'regler' => 'soc_target'); }
    return $l;
}

/** Die Ladevorgaenge der letzten sieben Tage; das Plugin fuehrt sie nur mit der Preisquelle. */
function rn_schaubild_weitere(array $alle, array $c)
{
    $d = rn_json_lesen(rn_paths(false)['datadir'] . '/ladungen.json');
    $liste = isset($d['liste']) && is_array($d['liste']) ? $d['liste'] : array();
    if (!$alle || (!$liste && !rn_ja($c, 'haus_strompreis_ein'))) { return array(); }
    $von = strtotime('today -6 days');
    $spuren = array();
    foreach ($alle as $nr => $x) {
        $s = array();
        $kwh = 0;
        foreach ($liste as $l) {
            if (!is_array($l) || !isset($l['fz'], $l['beginn'], $l['ende']) || (int) $l['fz'] !== $nr || $l['ende'] < $von) { continue; }
            $t = array();
            if (isset($l['kwh']) && $l['kwh'] > 0) { $t[] = rn_schaubild_mit($l['kwh'], 'kWh', 1); $kwh += $l['kwh']; }
            if (isset($l['kosten_eur']) && $l['kosten_eur'] >= 0) { $t[] = rn_schaubild_mit($l['kosten_eur'], '€', 2); }
            $s[] = array('von' => (int) $l['beginn'], 'bis' => (int) $l['ende'], 'art' => $nr - 1, 'text' => implode(', ', $t));
        }
        if ($s) { $spuren[] = array('name' => $x['name'], 'unter' => $kwh > 0 ? rn_schaubild_mit($kwh, 'kWh', 1) : '', 'strecken' => $s); }
    }
    return array(array('art' => 'zeitleiste', 'id' => 'ladungen', 'titel' => rn_t('BILD.T_LADUNGEN'), 'von' => $von, 'bis' => strtotime('tomorrow'), 'jetzt' => time(),
                       'spuren' => $spuren, 'legende' => array(), 'leer' => rn_t('BILD.L_LADUNGEN')));
}

function rn_schaubild_regler($nr, array $x, array $c)
{
    $r = array();
    $still = array('rueckmeldung' => false, 'sperre' => $x['vin'] === '' ? rn_t('BILD.S_VIN') : '');
    if ($x['laedt'] !== null) { $r[] = rn_schaubild_ein_regler($nr, 'laden', rn_t('BILD.R_LADEN'), $x['laedt'] === 1 ? 'chargestop' : 'chargenow', $c, $still + array('wert' => $x['laedt'])); }
    $r[] = rn_schaubild_ein_regler($nr, 'klima_an', rn_t('BILD.R_KLIMA_EIN'), 'acnow', $c, $still);
    $r[] = rn_schaubild_ein_regler($nr, 'klima_aus', rn_t('BILD.R_KLIMA_AUS'), 'acoff', $c, $still);
    if ($x['plan'] !== null) { $r[] = rn_schaubild_ein_regler($nr, 'ladeplan', rn_t('BILD.R_LADEPLAN'), $x['plan'] === 1 ? 'cmoff' : 'cmon', $c, $still + array('wert' => $x['plan'])); }
    return $r;
}

/** Eigene Einstellungen, geprueft und gespeichert wie im Reiter Einstellungen. */
function rn_schaubild_einstellungen(array $c)
{
    $e = array('einstellung' => true);
    $r = array(
        $e + array('id' => 'ac_temp', 'name' => rn_t('BILD.R_ACTEMP'), 'wert' => (int) $c['ac_temp'], 'einheit' => '°C', 'min' => 16, 'max' => 30, 'schritt' => 1),
        $e + array('id' => 'bl_schwelle', 'name' => rn_t('BILD.R_SCHWELLE'), 'wert' => (int) $c['bl_schwelle'], 'einheit' => '%', 'min' => 1, 'max' => 99, 'schritt' => 1),
    );
    if (is_numeric($c['soc_target'])) {
        $r[] = $e + array('id' => 'soc_target', 'name' => rn_t('BILD.R_ZIEL'), 'wert' => (int) $c['soc_target'], 'einheit' => '%', 'min' => 20, 'max' => 100, 'schritt' => 1, 'hilfe' => rn_t('BILD.H_ZIEL'));
    }
    return $r;
}

function rn_schaubild_einstellen($id, $wert)
{
    $c = rn_config_read(false);
    if (!in_array($id, array('ac_temp', 'bl_schwelle', 'soc_target'), true) || !rn_wert_pruefen($id, (string) $wert)) { return rn_t('BILD.F_WERT'); }
    if ($id === 'soc_target' && is_numeric($c['soc_min']) && (int) $c['soc_min'] > (int) $wert) { return rn_t('TEXT.F_SOC_REIHENFOLGE'); }
    $c[$id] = (string) $wert;
    return rn_config_write($c) ? true : rn_t('BILD.F_SPEICHERN');
}

/** Was den Befehl jetzt aufhielte, in der Reihenfolge von rn_befehl_annehmen(). */
function rn_schaubild_sperre($befehl, $wert)
{
    $c = rn_config_read(false);
    $g = array();
    if ($befehl !== 'auffrischen' && $c['steuerung_ein'] !== 'Y') { $g[] = sprintf(rn_t('BILD.S_HAKEN'), rn_t('TEXT.L_STEUERUNG')); }
    if ((string) $c['username'] === '' || (string) $c['password'] === '') { $g[] = rn_t('BILD.S_ZUGANG'); }
    return implode(' ', $g);
}

/** Das Feld 'fahrzeug' der Karte, oder null, wenn das Fahrzeug nichts davon meldet. */
function rn_schaubild_oben(array $t, array $f, $verriegelt, $kabel, $laedt)
{
    $o = array('tueren' => array($t['vl'], $t['vr'], $t['hl'], $t['hr']), 'fenster' => array($f['vl'], $f['vr'], $f['hl'], $f['hr']),
               'haube' => $t['haube'], 'klappe' => $t['klappe'], 'stecker' => $laedt === 1 ? 2 : $kabel, 'verriegelt' => $verriegelt);
    $da = array_filter(array_merge($o['tueren'], $o['fenster'], array($o['haube'], $o['klappe'], $o['stecker'], $o['verriegelt'])), function ($x) { return $x !== null; });
    return $da ? $o : null;
}

function rn_schaubild_offen(array $x)
{
    $o = $x['fahrzeug'];
    return $x['weitere'] !== '' || ($o !== null && in_array(1, array_merge($o['tueren'], $o['fenster'], array($o['haube'], $o['klappe'])), true));
}

function rn_schaubild_karte(array $x, array $regler)
{
    $w = array();
    if ($x['laedt'] === 1 && $x['leistung'] !== null) { $w[] = array(rn_t('BILD.W_LEISTUNG'), rn_schaubild_mit($x['leistung'], 'kW', 1)); }
    if ($x['laedt'] === 1 && $x['fertig'] !== null && $x['fertig'] > time()) { $w[] = array(rn_t('BILD.W_FERTIG'), rn_schaubild_uhr($x['fertig'])); }
    if ($x['klima'] !== null) { $w[] = array(rn_t('BILD.W_KLIMA'), rn_t($x['klima'] === 1 ? 'SCHAUBILD.AN' : 'SCHAUBILD.AUS')); }
    if ($x['zieltemp'] !== null) { $w[] = array(rn_t('BILD.W_ZIELTEMP'), rn_schaubild_mit($x['zieltemp'], '°C', 1)); }
    if ($x['aussen'] !== null) { $w[] = array(rn_t('BILD.W_AUSSEN'), rn_schaubild_mit($x['aussen'], '°C', 1)); }
    if ($x['km'] !== null) { $w[] = array(rn_t('BILD.W_KM'), rn_schaubild_mit($x['km'], 'km')); }
    if (!empty($x['sammel']['T'])) { $w[] = array(rn_t('BILD.W_TUEREN'), rn_t('BILD.EINE_TUER')); }
    if (!empty($x['sammel']['F'])) { $w[] = array(rn_t('BILD.W_FENSTER'), rn_t('BILD.EIN_FENSTER')); }
    if ($x['weitere'] !== '') { $w[] = array(rn_t('BILD.W_WEITERE'), $x['weitere']); }
    foreach ($x['mehr'] as $m) { $w[] = $m; }
    $lage = !$x['ok'] ? 'fehler' : ($x['erreichbar'] === 0 ? 'weg' : (rn_schaubild_offen($x) ? 'warn' : ($x['laedt'] === 1 ? 'an' : 'aus')));
    $text = !$x['ok'] ? rn_t('BILD.Z_AUSFALL') : ($x['erreichbar'] === 0 ? rn_t('BILD.Z_WEG') : ($x['modell'] === $x['name'] ? '' : $x['modell']));
    $k = array('name' => $x['name'], 'text' => $text, 'lage' => $lage, 'werte' => $w, 'regler' => $regler);
    if ($x['fahrzeug'] !== null) { $k['fahrzeug'] = $x['fahrzeug']; }
    return $k;
}

function rn_schaubild_ringe(array $x)
{
    $aus = array();
    if ($x['soc'] !== null) {
        $aus[] = array('name' => $x['name'], 'wert' => $x['soc'], 'einheit' => '%',
            'unter' => $x['reichweite'] === null ? '' : sprintf(rn_t('BILD.REICHWEITE'), rn_schaubild_mit($x['reichweite'], 'km')),
            'art' => $x['soc'] < 10 ? 'schlecht' : ($x['soc'] < 20 ? 'warn' : 'gut'),
            'marken' => $x['grenze'] === null ? array() : array(array('name' => rn_t('BILD.GRENZE'), 'wert' => $x['grenze'])));
    }
    if ($x['tank'] !== null) {
        $aus[] = array('name' => sprintf(rn_t('BILD.TANK'), $x['name']), 'wert' => $x['tank'], 'einheit' => '%',
            'unter' => $x['reichweite_gesamt'] === null ? '' : sprintf(rn_t('BILD.REICHWEITE'), rn_schaubild_mit($x['reichweite_gesamt'], 'km')),
            'art' => $x['tank'] < 10 ? 'warn' : 'gut');
    }
    return $aus;
}

function rn_schaubild()
{
    $c = rn_config_read(false);
    $L = array('karten' => array(), 'ringe' => array(), 'reihen' => array(), 'linien' => array(), 'regler' => array());
    $alle = rn_schaubild_fahrzeuge($c);
    foreach ($alle as $nr => $x) {
        $r = rn_schaubild_regler($nr, $x, $c);
        $ids = array_column($r, 'id');
        $L['karten'][] = rn_schaubild_karte($x, $ids);
        $L['ringe'] = array_merge($L['ringe'], rn_schaubild_ringe($x));
        $L['regler'] = array_merge($L['regler'], $r);
        $p = rn_schaubild_verlauf($nr);
        if ($p) { $L['reihen'][] = array('name' => $x['soc'] === null && $x['tank'] !== null ? sprintf(rn_t('BILD.TANK'), $x['name']) : $x['name'], 'punkte' => $p); }
        if ($p && $x['grenze'] !== null) {
            $g = array('name' => rn_t('BILD.GRENZE') . (count($alle) > 1 ? ' ' . $x['name'] : ''), 'wert' => $x['grenze'], 'art' => 'plan');
            if (in_array('f' . $nr . '_keine', $ids, true)) { $g['regler'] = 'f' . $nr . '_keine'; }
            $L['linien'][] = $g;
        }
    }
    $L['linien'] = $L['reihen'] ? rn_schaubild_linien($c) : array();
    $teile = array(
        array('art' => 'karten', 'id' => 'fahrzeuge', 'titel' => rn_t('BILD.T_KARTEN'), 'text' => $alle ? rn_t('BILD.X_KARTEN') : '', 'karten' => $L['karten'], 'leer' => rn_t('BILD.L_KARTEN')),
        array('art' => 'ring', 'id' => 'ladestand', 'titel' => rn_t('BILD.T_RING'), 'ringe' => $L['ringe'], 'leer' => rn_t('BILD.L_RING')),
        array('art' => 'verlauf', 'id' => 'verlauf', 'titel' => rn_t('BILD.T_VERLAUF'), 'einheit' => '%', 'min' => 0, 'max' => 100, 'von' => strtotime('today -6 days'), 'bis' => time(),
              'luecke' => 8 * 86400, 'reihen' => $L['reihen'], 'linien' => $L['linien'], 'leer' => rn_t('BILD.L_VERLAUF')),
    );
    if ($alle) {
        $L['regler'][] = array('id' => 'auffrischen', 'name' => rn_t('BILD.R_ABRUF'), 'befehl' => 'auffrischen', 'rueckmeldung' => false, 'http' => rn_schaubild_adresse('abruf', 0, $c));
    }
    if ($alle) { $L['regler'] = array_merge($L['regler'], rn_schaubild_einstellungen($c)); }
    return array('stand' => rn_schaubild_stand(), 'alt_ab' => 3 * max(180, rn_schaubild_takt($c)), 'hinweis' => rn_schaubild_hinweis($c),
                 'teile' => array_merge($teile, rn_schaubild_weitere($alle, $c)), 'regler' => $L['regler']);
}

/** Der offene Aufruf desselben Befehls; '' ohne Aktionstoken oder bei abgeschaltetem Endpunkt. */
function rn_schaubild_adresse($aktion, $nr, array $c)
{
    if ($aktion === '' || !rn_ja($c, 'endpunkt_ein') || (string) $c['aktionstoken'] === '') { return ''; }
    return 'http://' . rn_rechnername() . '/plugins/' . rn_paths()['plugin'] . '/index.php?token=' . rawurlencode((string) $c['aktionstoken']) . '&aktion=' . $aktion . ($nr > 1 ? '&fahrzeug=' . $nr : '');
}

/** Ein Regler je Fahrzeug: Fahrzeug 1 unter <name>, die weiteren unter {nr}/<name>. */
function rn_schaubild_ein_regler($nr, $befehl, $name, $aktion, array $c, array $mehr = array())
{
    return $mehr + array('id' => 'f' . $nr . '_' . $befehl, 'name' => $name, 'befehl' => ($nr === 1 ? '' : '{nr}/') . $befehl,
                         'teile' => $nr === 1 ? array() : array('nr' => $nr), 'http' => rn_schaubild_adresse($aktion, $nr, $c));
}

/** Der Block steht in config.php flach als schaubild_takt und schaubild_steuern. */
function rn_schaubild_cfg()
{
    $c = rn_config_read(false);
    $c['schaubild'] = array('takt' => $c['schaubild_takt'], 'steuern' => $c['schaubild_steuern']);
    return $c;
}

function rn_schaubild_speichern($block)
{
    $c = rn_config_read(false);
    foreach (array('takt', 'steuern') as $k) { $c['schaubild_' . $k] = (string) $block[$k]; }
    return rn_config_write($c) ? true : rn_t('BILD.F_SPEICHERN');
}

/** Die Befehlstabelle der Bruecke; im Protokoll steht der Befehl ohne den Zusatz "ueber MQTT". */
function rn_schaubild_befehle()
{
    foreach (array(rn_paths(false)['home'] . '/bin/plugins/' . rn_paths(false)['plugin'] . '/befehle_zuordnung.php', dirname(__DIR__, 2) . '/bin/befehle_zuordnung.php') as $f) {
        if (!is_file($f)) { continue; }
        $z = require $f;
        foreach (array('laden' => array('chargestop', 'chargenow'), 'klima_an' => array('', 'acnow'), 'klima_aus' => array('', 'acoff'), 'ladeplan' => array('cmoff', 'cmon')) as $n => $a) {
            foreach (array($n, '{nr}/' . $n) as $k) {
                if (!isset($z['befehle'][$k])) { continue; }
                $z['befehle'][$k]['tun'] = function ($w, $t) use ($a) {
                    rn_http_zeitschranke(array(10, 15));
                    return rn_befehl_quittung(rn_befehl_annehmen($a[(string) $w === '1' ? 1 : 0], isset($t['nr']) ? (int) $t['nr'] : 1, 'http', rn_config_read(false)));
                };
            }
        }
        return $z;
    }
    return array();
}

function rn_schaubild_linie()
{
    return array('t' => 'rn_t', 'titel' => 'Renault NG', 'bild' => 'rn_schaubild', 'cfg' => 'rn_schaubild_cfg',
                 'speichern' => 'rn_schaubild_speichern', 'einstellen' => 'rn_schaubild_einstellen', 'befehle' => 'rn_schaubild_befehle', 'sperre' => 'rn_schaubild_sperre');
}
}
return rn_schaubild_linie();
