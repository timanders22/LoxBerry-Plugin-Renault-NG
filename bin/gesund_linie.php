<?php
/* Angaben fuer den Healthcheck (bin/healthcheck, gesund.php). */
return array(
    'name' => 'Renault NG',
    'bibliothek' => 'htmlauth/rn_lib.php',
    'lage' => 'rn_gesund_lage',
    'takt' => array('cron.01min', 'cron.03min', 'cron.10min'),
    'konfig' => array('config.php' => '.backup.config.php'),
);
