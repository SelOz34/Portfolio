<?php

declare(strict_types=1);

// Contact form configuration.
$testMode = getenv('CONTACT_TEST_MODE') === '1';

// Allowed browser origins for development and production.
$allowedOrigins = [
    'http://localhost:4200',
    'http://127.0.0.1:4200',
    'https://portfolio.selim-ozbek.de',
];

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');

function respond(int $status, array $data): never
{
    http_response_code($status);

    echo json_encode(
        $data,
        JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE
    );

    exit;
}

$origin = $_SERVER['HTTP_ORIGIN'] ?? null;

if ($origin !== null) {
    if (!in_array($origin, $allowedOrigins, true)) {
        respond(403, [
            'success' => false,
            'error' => 'Origin not allowed',
        ]);
    }

    header('Access-Control-Allow-Origin: ' . $origin);
    header('Vary: Origin');
    header('Access-Control-Allow-Methods: POST, OPTIONS');
    header('Access-Control-Allow-Headers: Content-Type');
}

$method = $_SERVER['REQUEST_METHOD'] ?? '';

if ($method === 'OPTIONS') {
    http_response_code(204);
    exit;
}

if ($method !== 'POST') {
    header('Allow: POST, OPTIONS');

    respond(405, [
        'success' => false,
        'error' => 'Method not allowed',
    ]);
}

$contentType = $_SERVER['CONTENT_TYPE'] ?? '';

if (!preg_match(
    '~^application/json(?:\s*;|$)~i',
    $contentType
)) {
    respond(415, [
        'success' => false,
        'error' => 'Content type must be application/json',
    ]);
}

// Limit the request body to 16 KB.
$maxBodyBytes = 16384;
$contentLength = (int) ($_SERVER['CONTENT_LENGTH'] ?? 0);

if ($contentLength > $maxBodyBytes) {
    respond(413, [
        'success' => false,
        'error' => 'Request too large',
    ]);
}

$input = file_get_contents(
    'php://input',
    false,
    null,
    0,
    $maxBodyBytes + 1
);

if ($input === false || strlen($input) > $maxBodyBytes) {
    respond(413, [
        'success' => false,
        'error' => 'Request too large',
    ]);
}

try {
    $params = json_decode(
        $input,
        false,
        16,
        JSON_THROW_ON_ERROR
    );
} catch (JsonException $exception) {
    respond(400, [
        'success' => false,
        'error' => 'Invalid JSON',
    ]);
}

if (!is_object($params)) {
    respond(400, [
        'success' => false,
        'error' => 'Invalid JSON structure',
    ]);
}

$name = $params->name ?? null;
$email = $params->email ?? null;
$message = $params->message ?? null;
$website = $params->website ?? '';

if (
    !is_string($name) ||
    !is_string($email) ||
    !is_string($message) ||
    !is_string($website)
) {
    respond(400, [
        'success' => false,
        'error' => 'Invalid input types',
    ]);
}

// Optional honeypot field for basic bot detection.
if ($website !== '') {
    respond(400, [
        'success' => false,
        'error' => 'Invalid submission',
    ]);
}

$name = trim($name);
$email = trim($email);
$message = trim($message);

if (
    $name === '' ||
    strlen($name) > 200 ||
    !filter_var($email, FILTER_VALIDATE_EMAIL) ||
    strlen($email) > 254 ||
    $message === '' ||
    strlen($message) > 5000
) {
    respond(400, [
        'success' => false,
        'error' => 'Invalid input data',
    ]);
}

// Prepare escaped HTML email content.
$safeName = htmlspecialchars(
    $name,
    ENT_QUOTES | ENT_SUBSTITUTE,
    'UTF-8'
);

$safeEmail = htmlspecialchars(
    $email,
    ENT_QUOTES | ENT_SUBSTITUTE,
    'UTF-8'
);

$safeMessage = nl2br(
    htmlspecialchars(
        $message,
        ENT_QUOTES | ENT_SUBSTITUTE,
        'UTF-8'
    )
);

$subject = 'Website Contact Form';

$mailBody = "
    <strong>Name:</strong> {$safeName}<br>
    <strong>Email:</strong> {$safeEmail}<br><br>
    <strong>Message:</strong><br>
    {$safeMessage}
";

// Local test mode does not contact the SMTP server.
if ($testMode) {
    respond(200, [
        'success' => true,
        'simulated' => true,
        'message' => 'Local test successful. No email was sent.',
    ]);
}

$mailerDirectory = '/home/u358772734/portfolio-mailer';
$autoloadPath = $mailerDirectory . '/vendor/autoload.php';
$configPath = $mailerDirectory . '/smtp-config.php';
$rateLimitDirectory = $mailerDirectory . '/rate-limit';

if (
    !is_readable($autoloadPath) ||
    !is_readable($configPath) ||
    !is_dir($rateLimitDirectory) ||
    !is_writable($rateLimitDirectory)
) {
    error_log('Contact form: SMTP dependencies or rate-limit storage unavailable');
    respond(503, [
        'success' => false,
        'error' => 'Email service unavailable',
    ]);
}

// Limit submissions per client IP to three within fifteen minutes.
$clientIp = $_SERVER['REMOTE_ADDR'] ?? '';
if (!filter_var($clientIp, FILTER_VALIDATE_IP)) {
    respond(400, ['success' => false, 'error' => 'Invalid client address']);
}

$limitFile = $rateLimitDirectory . '/' . hash('sha256', $clientIp) . '.json';
$limitHandle = fopen($limitFile, 'c+');
if ($limitHandle === false) {
    error_log('Contact form: could not open rate-limit file');
    respond(503, ['success' => false, 'error' => 'Email service unavailable']);
}

if (!flock($limitHandle, LOCK_EX)) {
    fclose($limitHandle);
    respond(503, ['success' => false, 'error' => 'Email service unavailable']);
}

$history = json_decode(stream_get_contents($limitHandle) ?: '[]', true);
$now = time();
$history = is_array($history) ? $history : [];
$history = array_values(array_filter(
    $history,
    static fn ($value): bool => is_int($value) && $value > $now - 900
));

if (count($history) >= 3) {
    flock($limitHandle, LOCK_UN);
    fclose($limitHandle);
    header('Retry-After: 900');
    respond(429, ['success' => false, 'error' => 'Too many requests']);
}

$history[] = $now;
rewind($limitHandle);
$encodedHistory = json_encode($history);
$stored = $encodedHistory !== false
    && ftruncate($limitHandle, 0)
    && fwrite($limitHandle, $encodedHistory) === strlen($encodedHistory)
    && fflush($limitHandle);
flock($limitHandle, LOCK_UN);
fclose($limitHandle);

if (!$stored) {
    error_log('Contact form: could not update rate-limit file');
    respond(503, ['success' => false, 'error' => 'Email service unavailable']);
}

require_once $autoloadPath;

try {
    $config = require $configPath;
    if (!is_array($config)) {
        throw new RuntimeException('Invalid SMTP configuration');
    }

    $mail = new \PHPMailer\PHPMailer\PHPMailer(true);
    $mail->isSMTP();
    $mail->Host = $config['host'];
    $mail->Port = (int) $config['port'];
    $mail->SMTPAuth = true;
    $mail->Username = $config['username'];
    $mail->Password = $config['password'];
    $mail->SMTPSecure = \PHPMailer\PHPMailer\PHPMailer::ENCRYPTION_SMTPS;
    $mail->CharSet = 'UTF-8';
    $mail->Timeout = 15;

    $mail->setFrom($config['from_email'], $config['from_name']);
    $mail->addAddress($config['to_email']);
    $mail->addReplyTo($email, $name);
    $mail->Subject = $subject;
    $mail->isHTML(true);
    $mail->Body = $mailBody;
    $mail->AltBody = "Name: {$name}\nEmail: {$email}\n\nMessage:\n{$message}";
    $mail->send();
} catch (\Throwable $exception) {
    error_log('Contact form: SMTP delivery failed (' . get_class($exception) . ')');
    respond(500, ['success' => false, 'error' => 'Mail delivery failed']);
}

respond(200, [
    'success' => true,
    'simulated' => false,
]);
