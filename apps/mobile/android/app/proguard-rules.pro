# Usado pelo Flutter na versão de lançamento (R8).
# O ML Kit cria os registradores por reflexão. Sem o construtor, a leitura de etiqueta falha sempre, e só nessa versão.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
