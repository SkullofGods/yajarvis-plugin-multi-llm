# Необязательное хранилище Multi LLM

Если уже есть сервер, выполните на нём `cd /opt/yajarvis-voices && sh launch.sh probe`. Скопируйте выведенный внутренний IPv4 в настройки Multi LLM → «Личное хранилище», сохраните и нажмите «Проверить личное хранилище». Токен хранится в прежнем поле `vault_token`. При смене сервера обязательно замените и токен.

## Новый сервер

Нужен Linux с systemd, Python 3, iproute2 и WireGuard (хост с `wg` или контейнер Amnezia с `wg` и `nsenter` на хосте). Скопируйте содержимое папки `server` в отдельную папку на VPS. Из неё выполните с правами администратора:

```sh
sh install.sh
install -m 600 vault.py launch.sh deploy.sh /opt/yajarvis-voices/
install -m 600 voices.json /opt/yajarvis-voices/example.json
cd /opt/yajarvis-voices
umask 077
read -rp 'IPv4 колонки в WireGuard без /32: ' peer
read -rp 'Публичный ключ сервера из секции Peer: ' pub
printf '%s\n' "$peer" >peer
printf '%s\n' "$pub" >server.pub
sh deploy.sh
```

В панели укажите `VAULT_IP` и секрет из `/opt/yajarvis-voices/token`. Не присылайте его в чат. Сервис слушает только интерфейс VPN, принимает одну колонку и использует HTTP внутри зашифрованного туннеля. Не открывайте порт 18765 в интернете. При пересоздании контейнера: `systemctl restart yajarvis-vault`.

Для голосовых пресетов используйте Gemini TTS и редактируйте `catalog/voices.json` по примеру. Для личных реплик поместите PCM16 LE mono 24 кГц в `samples/dota2/<id>.pcm` (до 700 000 байт, ID см. в `main.lua`). Для дополнительного синтеза в `/opt/yajarvis-tts` разместите `engine/engine.py`, своё окружение `env` с `piper-tts==1.3.0 onnxruntime==1.22.1 numpy==1.26.4` и свои разрешённые образцы `pudge.raw`, `windranger.raw` (PCM16 LE mono 22050 Гц, 10–40 секунд). `sh engine/models.sh` загружает базовые модели. Установите `engine/yajarvis-tts.service` в `/etc/systemd/system/` и выполните `systemctl daemon-reload` и `systemctl enable --now yajarvis-tts`. Файлы движка должны быть доступны DynamicUser. Если движка и реплик нет, выключите «Голоса OpenVoice и реплики».
