"""Adds CardioReg's settings to the Android manifest that `flutter create` generates."""
import sys

path = sys.argv[1]
s = open(path).read()
s = s.replace('android:label="cardioreg"', 'android:label="CardioReg"')
if 'android:allowBackup' not in s:  # our own encrypted backup is used instead of Android's
    s = s.replace('<application', '<application android:allowBackup="false"', 1)
if 'android.permission.INTERNET' not in s:  # used only by lib/ai, to reach the AI the user chose
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
if 'android.intent.action.SEND' not in s:  # "Share → CardioReg" for Claude's reply
    share = ('</intent-filter>\n            <intent-filter>\n'
             '                <action android:name="android.intent.action.SEND"/>\n'
             '                <category android:name="android.intent.category.DEFAULT"/>\n'
             '                <data android:mimeType="text/plain"/>\n'
             '            </intent-filter>')
    s = s.replace('</intent-filter>', share, 1)
if 'com.google.mlkit.vision.DEPENDENCIES' not in s:  # ask Play services to install the scanner module early
    s = s.replace('</application>',
                  '    <meta-data android:name="com.google.mlkit.vision.DEPENDENCIES" android:value="document_ui"/>\n'
                  '    </application>', 1)
open(path, 'w').write(s)
print('manifest patched')
