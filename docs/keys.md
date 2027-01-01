# Add keys

Both services are optional. Enter keys only in the app's settings: they are saved in the iPhone's Keychain.

## Amazon's voices

1. In the AWS console, create an IAM user that may only use `polly:SynthesizeSpeech`.
2. Create an access key for that user.
3. Enter the access key ID and the secret access key in the app.

Amazon charges for the generated text. Each word is requested once per voice and then kept on the iPhone.

## Pronunciation symbols

1. Register at [dictionaryapi.com](https://dictionaryapi.com) and request a key for the Collegiate Dictionary, the
   Learner's Dictionary, or both.
2. Enter it in the app.

The Collegiate Dictionary uses Merriam-Webster's own symbols, the Learner's Dictionary the international ones (IPA).
Check Merriam-Webster's terms before you distribute the app: the free keys are for non-commercial use.
