// Application-owned UI copy only. Report descriptions, school names and manual
// notification contents are shown exactly as their authors entered them.
const translations = <String, (String, String)>{
  'Previous organizations': ('以前的单位', 'Organizaciones anteriores'),
  'Choose another organization': ('选择其他单位', 'Elegir otra organización'),
  'Remove from my organizations': ('从我的单位中移除', 'Quitar de mis organizaciones'),
  'Remove from my organizations?': (
    '从我的单位中移除？',
    '¿Quitar de mis organizaciones?',
  ),
  'Remove': ('移除', 'Quitar'),
  'You will leave this organization and stop receiving its alerts.': (
    '你将退出这个单位，并停止接收它的提醒。',
    'Saldrás de esta organización y dejarás de recibir sus alertas.',
  ),
  'This removes the previous organization from your personal list.': (
    '这个旧单位将从你的个人列表中移除。',
    'Se quitará esta organización anterior de tu lista personal.',
  ),
  'Removed from your organizations.': (
    '已从我的单位中移除。',
    'Se quitó de tus organizaciones.',
  ),
  'Could not remove this organization. Please try again.': (
    '移除失败，请重试。',
    'No se pudo quitar la organización. Inténtalo de nuevo.',
  ),
  'Could not load your previous organizations.': (
    '无法加载以前的单位。',
    'No se pudieron cargar tus organizaciones anteriores.',
  ),
  'Could not start your sign-in session.': (
    '登录页面加载失败，请重试。',
    'No se pudo iniciar la sesión de acceso.',
  ),
  'Organizations and places': ('单位与地点', 'Organizaciones y lugares'),
  'Find places on map': ('在地图上查找单位', 'Buscar lugares en el mapa'),
  'Personal alert radius': ('我的提醒半径', 'Radio de mis alertas'),
  'Flag radius': ('旗帜半径', 'Radio de la bandera'),
  'Edit flag radius': ('调整旗帜半径', 'Cambiar el radio de la bandera'),
  'Could not save radius. Try again.': (
    '半径保存失败，请重试。',
    'No se pudo guardar el radio. Inténtalo de nuevo.',
  ),
  'Could not save your answer. Check your connection and proximity to the flag.':
      (
        '回答保存失败，请检查网络，确认你在旗帜附近。',
        'No se pudo guardar tu respuesta. Comprueba tu conexión y la distancia a la bandera.',
      ),
  'Radius': ('半径', 'Radio'),
  'Save': ('保存', 'Guardar'),
  'Search by place name': ('搜索地点名称', 'Buscar por nombre del lugar'),
  'Education': ('学校与教育', 'Educación'),
  'Government': ('政府与公共机构', 'Gobierno'),
  'Food and drink': ('餐饮', 'Comida y bebida'),
  'Health': ('医疗', 'Salud'),
  'Shopping': ('购物', 'Comercios'),
  'Other places': ('其他地点', 'Otros lugares'),
  'Zoom in on a neighborhood, then open Places again.': (
    '请放大到想查看的街区，再打开单位与地点。',
    'Acerca el mapa a un barrio y vuelve a abrir Lugares.',
  ),
  'Could not load map places. Retry': (
    '地点加载失败，点此重试',
    'No se pudieron cargar los lugares. Reintentar',
  ),
  'Could not load saved organizations.': (
    '无法加载已保存的单位。',
    'No se pudieron cargar las organizaciones guardadas.',
  ),
  'Loading…': ('加载中…', 'Cargando…'),
  'No matching places in this area.': (
    '此区域没有匹配的地点。',
    'No hay lugares que coincidan en esta zona.',
  ),
  'Leave this organization': ('退出这个单位', 'Salir de esta organización'),
  'Choose this organization': ('选为我的单位', 'Elegir esta organización'),
  'Reports in the last 24 hours': (
    '近 24 小时的举报',
    'Reportes de las últimas 24 horas',
  ),
  'Could not load reports. Retry': (
    '举报加载失败，点此重试',
    'No se pudieron cargar los reportes. Reintentar',
  ),
  'No recent reports around this place.': (
    '这个地点附近暂无近期举报。',
    'No hay reportes recientes cerca de este lugar.',
  ),
  'JPEG, PNG, MP4 or MOV · Up to 6 MiB each. Avoid showing faces or personal details.':
      (
        '支持 JPEG、PNG、MP4、MOV，每个最多 6 MiB。请避开人脸和个人信息。',
        'JPEG, PNG, MP4 o MOV · Hasta 6 MiB por archivo. Evita mostrar rostros o datos personales.',
      ),
  'Choose a nonempty file up to 6 MiB.': (
    '请选择非空文件，最大 6 MiB。',
    'Elige un archivo que no esté vacío y que no supere los 6 MiB.',
  ),
  'Choose a JPEG, PNG, MP4 or MOV file.': (
    '请选择 JPEG、PNG、MP4 或 MOV 文件。',
    'Elige un archivo JPEG, PNG, MP4 o MOV.',
  ),
  'This report already has 3 attachments.': (
    '这条举报已有 3 个附件。',
    'Este reporte ya tiene 3 archivos adjuntos.',
  ),
  'This attachment could not be opened.': (
    '无法打开这个附件。',
    'No se pudo abrir este archivo.',
  ),
  'Could not upload the attachment. Check your connection and try again.': (
    '附件上传失败，请检查网络后重试。',
    'No se pudo subir el archivo. Revisa tu conexión y vuelve a intentarlo.',
  ),
  'Could not load attachments. Reopen to retry.': (
    '附件加载失败，请重新打开再试。',
    'No se pudieron cargar los archivos. Vuelve a abrirlos para reintentar.',
  ),
  'View or add attachments': ('查看或补充附件', 'Ver o añadir archivos'),
  'View attachments': ('查看附件', 'Ver archivos adjuntos'),
  'Report attachments': ('举报附件', 'Archivos del reporte'),
  'No attachments yet.': ('暂时没有附件。', 'Aún no hay archivos adjuntos.'),
  'Add photo or video': ('添加照片或视频', 'Añadir foto o video'),
  'Add photo or video (optional)': (
    '添加照片或视频（选填）',
    'Añadir foto o video (opcional)',
  ),
  'Remove attachment': ('移除附件', 'Quitar archivo'),
  'Retry upload': ('重新上传', 'Reintentar la subida'),
  'Your flag is published.': ('旗帜已发布。', 'Tu marcador ya está publicado.'),
  'Add later in My reports': ('稍后到「我的举报」补传', 'Añadir después en Mis reportes'),
  'Save video to watch': ('保存视频以观看', 'Guardar el video para verlo'),
  'Photo {v0}': ('照片 {v0}', 'Foto {v0}'),
  'Video {v0}': ('视频 {v0}', 'Video {v0}'),
  'Photo': ('照片', 'Foto'),
  'Video': ('视频', 'Video'),
  'Play': ('播放', 'Reproducir'),
  'Pause': ('暂停', 'Pausar'),
  'Organization alert area': ('单位提醒区域', 'Zona de alertas de la organización'),
  'Set alert area': ('设置提醒区域', 'Definir zona de alertas'),
  'Edit alert area': ('编辑提醒区域', 'Editar zona de alertas'),
  'View alert area': ('查看提醒区域', 'Ver zona de alertas'),
  'Save area': ('保存区域', 'Guardar zona'),
  'Saving…': ('正在保存…', 'Guardando…'),
  'Area radius: {v0} m': ('区域半径：{v0} 米', 'Radio de la zona: {v0} m'),
  'Area radius: {v0} m · 100 m surroundings': (
    '区域半径：{v0} 米 · 周边 100 米',
    'Radio: {v0} m · Alrededores: 100 m',
  ),
  'Alert area not set. Ask a manager to set it.': (
    '尚未设置提醒区域，请联系管理者设置。',
    'Zona de alertas sin definir. Pide a un administrador que la configure.',
  ),
  'All members receive reports in and around the organization area, even when they are elsewhere.':
      (
        '所有成员都能收到单位区域及周边的举报提醒，即使本人不在附近。',
        'Todos los miembros reciben reportes de la zona y sus alrededores, aunque estén en otro lugar.',
      ),
  'Zoom in and tap your school or organization to set its center.': (
    '放大地图，点击学校或单位的位置来设置中心。',
    'Acerca el mapa y toca tu centro educativo u organización para definir su centro.',
  ),
  'All members receive reports in this area and within 100 m around it, regardless of who reported them.':
      (
        '所有成员都会收到该区域及周边 100 米内的举报提醒，无论举报人属于哪个单位。',
        'Todos los miembros reciben reportes de esta zona y hasta 100 m alrededor, sin importar quién los publique.',
      ),
  'Location is unavailable. You can choose the area on the map.': (
    '暂时无法定位，可以在地图上手动选择区域。',
    'Ubicación no disponible. Puedes elegir la zona en el mapa.',
  ),
  'Could not save the organization area. Check your connection and manager access.':
      (
        '无法保存单位区域，请检查网络和管理者权限。',
        'No se pudo guardar la zona. Revisa tu conexión y tus permisos de administrador.',
      ),
  'Danger in your organization area': (
    '单位区域有危险举报',
    'Peligro en la zona de tu organización',
  ),
  'Organization area report: {v0}': (
    '单位区域举报：{v0}',
    'Reporte en la zona de tu organización: {v0}',
  ),
  'Organization area alerts are unavailable. Check your connection and retry.':
      (
        '单位区域提醒暂不可用，请检查网络后重试。',
        'Las alertas de tu organización no están disponibles. Revisa tu conexión e inténtalo de nuevo.',
      ),
  'Enable location for nearby alerts while SafeSpot is open. A private location check is saved only when an alert is recorded or you vote. You can also browse without location.':
      (
        '开启定位后，SafeSpot 打开期间可接收附近提醒。仅在保存提醒或投票时保存一次私密位置核验记录。也可以不使用定位浏览。',
        'Activa la ubicación para recibir alertas cercanas mientras SafeSpot esté abierto. Solo se guarda una comprobación privada al registrar una alerta o votar. También puedes explorar sin ubicación.',
      ),
  'Possibly incorrect report': ('可能不准确的举报', 'Reporte posiblemente incorrecto'),
  'Report details': ('举报详情', 'Detalles del reporte'),
  'Is this event still happening?': (
    '这里的事件还在发生吗？',
    '¿Sigue ocurriendo este incidente?',
  ),
  'Yes: {v0} · No: {v1}': ('是：{v0} · 否：{v1}', 'Sí: {v0} · No: {v1}'),
  'Yes, still here': ('是，仍在发生', 'Sí, sigue aquí'),
  'No, no longer here': ('否，已经结束', 'No, ya no está'),
  'At least 10 answers and 70% No will fade the flag as possibly incorrect. This does not confirm the area is safe.':
      (
        '至少 10 人回答且 70% 选择“否”后，旗帜会变淡并标记为可能不准确。这不代表已确认该区域安全。',
        'Con al menos 10 respuestas y un 70% de No, la bandera se atenúa como posiblemente incorrecta. Esto no confirma que la zona sea segura.',
      ),
  'Nearby users can answer once. Voting saves one private location check; it is not shown to other users.':
      (
        '附近用户每个举报时段可回答一次。投票会保存一次私密的位置核验记录，其他用户看不到该位置。',
        'Los usuarios cercanos pueden responder una vez por período. Se guarda una comprobación privada de ubicación, que no se muestra a otros usuarios.',
      ),
  'You have answered for this reporting period.': (
    '你已在本举报时段回答过。',
    'Ya respondiste en este período.',
  ),
  'Could not save your answer. You must be within 30 m, online, and answer only once per reporting period.':
      (
        '无法保存回答。请确认距离事件不超过 30 米、网络正常，且本举报时段尚未回答过。',
        'No se pudo guardar tu respuesta. Debes estar a menos de 30 m, tener conexión y responder solo una vez por período.',
      ),
  'Could not load your answer. Reopen this report to retry.': (
    '无法加载你的回答，请重新打开举报重试。',
    'No se pudo cargar tu respuesta. Vuelve a abrir el reporte.',
  ),
  'Could not load report details. Check your connection and retry.': (
    '无法加载举报详情，请检查网络后重试。',
    'No se pudieron cargar los detalles. Revisa la conexión e inténtalo de nuevo.',
  ),
  'This report is no longer available.': (
    '此举报已不可用。',
    'Este reporte ya no está disponible.',
  ),
  'Live report updates are unavailable. Reopen this report to retry.': (
    '暂时无法实时更新举报，请重新打开后重试。',
    'Las actualizaciones del reporte no están disponibles. Vuelve a abrirlo.',
  ),
  'Danger reported near you': ('你附近有危险举报', 'Peligro reportado cerca de ti'),
  'Danger nearby: {v0}. Is it still happening?': (
    '附近危险：{v0}。事件还在发生吗？',
    'Peligro cercano: {v0}. ¿Sigue ocurriendo?',
  ),
  'Nearby alerts are unavailable. Check your connection and location permission.':
      (
        '附近提醒暂不可用，请检查网络和定位权限。',
        'Las alertas cercanas no están disponibles. Revisa la conexión y el permiso de ubicación.',
      ),
  'Google sign-in is not available yet. Check Firebase setup.': (
    'Google 登录暂不可用，请检查 Firebase 配置。',
    'El acceso con Google no está disponible. Revisa la configuración de Firebase.',
  ),
  'Apple sign-in is not available yet. Check Firebase setup.': (
    'Apple 登录暂不可用，请检查 Firebase 配置。',
    'El acceso con Apple no está disponible. Revisa la configuración de Firebase.',
  ),
  'Review reports': ('查看举报', 'Revisar reportes'),
  'Help route concerns to the right team.': (
    '帮助将安全隐患转交相关团队。',
    'Ayuda a dirigir los incidentes al equipo adecuado.',
  ),
  'Manage support': ('支持管理', 'Gestionar asistencia'),
  'Manage users and local resources.': (
    '管理用户和本地资源。',
    'Gestiona usuarios y recursos locales.',
  ),
  'Language': ('语言', 'Idioma'),
  'Organization / school': ('单位／学校', 'Organización / centro educativo'),
  'Choose your organization': ('选择所属单位', 'Elige tu organización'),
  'No organization selected': ('尚未选择单位', 'Ninguna organización seleccionada'),
  'Choose / change organization': ('选择／更换单位', 'Elegir / cambiar organización'),
  'Managers and students can choose the same school or organization.': (
    '管理者和学生可选择同一所学校或单位。',
    'Los administradores y estudiantes pueden elegir el mismo centro u organización.',
  ),
  'Unit reports appear in the inbox of managers in that organization.': (
    '本单位的举报会通知同单位管理者的信箱。',
    'Los reportes de la organización llegan al buzón de sus administradores.',
  ),
  'No organizations yet. Ask a manager to add your school or organization.': (
    '暂无单位，请联系管理者添加学校或单位。',
    'Todavía no hay organizaciones. Pide a un administrador que añada tu centro u organización.',
  ),
  'Add organization': ('添加单位', 'Añadir organización'),
  'Organization name': ('单位名称', 'Nombre de la organización'),
  'Enter an organization name (2–100 characters).': (
    '请输入单位名称（2–100 个字符）。',
    'Introduce un nombre de entre 2 y 100 caracteres.',
  ),
  'Organization saved.': ('单位已保存。', 'Organización guardada.'),
  'Could not load organizations. Check your connection and retry.': (
    '无法加载单位，请检查网络后重试。',
    'No se pudieron cargar las organizaciones. Revisa tu conexión e inténtalo de nuevo.',
  ),
  'Could not save your organization. Check your connection and retry.': (
    '无法保存所属单位，请检查网络后重试。',
    'No se pudo guardar tu organización. Revisa tu conexión e inténtalo de nuevo.',
  ),
  'Joining an organization does not grant administrator access.': (
    '选择单位不会获得管理者权限。',
    'Elegir una organización no concede permisos de administrador.',
  ),
  'New report in your organization': (
    '本单位有新举报',
    'Nuevo reporte en tu organización',
  ),
  'Organization report': ('单位举报', 'Reporte de la organización'),
  'View report on map': ('在地图上查看举报', 'Ver reporte en el mapa'),
  'No organization': ('不加入单位', 'Sin organización'),
  'Welcome back': ('欢迎回来', 'Bienvenido de nuevo'),
  'Log in': ('登录', 'Iniciar sesión'),
  'Create an account': ('创建账号', 'Crear una cuenta'),
  'Sign up to continue to SafeSpot.': (
    '注册后继续使用 SafeSpot。',
    'Regístrate para continuar en SafeSpot.',
  ),
  'Log in to continue to SafeSpot.': (
    '登录后继续使用 SafeSpot。',
    'Inicia sesión para continuar en SafeSpot.',
  ),
  'Choose an account type': ('选择账号类型', 'Elige un tipo de cuenta'),
  'Regular account': ('学生／常规账号', 'Cuenta de estudiante / usuario'),
  'Normal account': ('学生／常规账号', 'Cuenta de estudiante / usuario'),
  'Manager account': ('管理者账号', 'Cuenta de administrador'),
  'Report concerns': ('举报安全隐患', 'Reportar incidentes'),
  'Requires approval': ('需要审批', 'Requiere aprobación'),
  'Manager access must be approved in Firebase before it becomes active.': (
    '管理者权限需要经过 Firebase 审批才能生效。',
    'Los permisos de administrador deben aprobarse en Firebase antes de activarse.',
  ),
  'Email': ('电子邮箱', 'Correo electrónico'),
  'Password': ('密码', 'Contraseña'),
  'Confirm password': ('确认密码', 'Confirmar contraseña'),
  'Show password': ('显示密码', 'Mostrar contraseña'),
  'Hide password': ('隐藏密码', 'Ocultar contraseña'),
  'Enter a valid email address': (
    '请输入有效邮箱地址',
    'Introduce un correo electrónico válido',
  ),
  'Enter a valid email address.': (
    '请输入有效邮箱地址。',
    'Introduce un correo electrónico válido.',
  ),
  'Password must be at least 6 characters': (
    '密码至少需要 6 个字符',
    'La contraseña debe tener al menos 6 caracteres',
  ),
  'Passwords do not match': ('两次输入的密码不一致', 'Las contraseñas no coinciden'),
  'Forgot password?': ('忘记密码？', '¿Olvidaste tu contraseña?'),
  'Create regular account': ('创建学生／常规账号', 'Crear cuenta de usuario'),
  'Create manager account': ('创建管理者账号', 'Crear cuenta de administrador'),
  'Already have an account? Log in': (
    '已有账号？登录',
    '¿Ya tienes cuenta? Inicia sesión',
  ),
  'Need an account? Create one': ('还没有账号？立即注册', '¿No tienes cuenta? Crea una'),
  'Continue with Google': ('使用 Google 继续', 'Continuar con Google'),
  'Continue with Apple': ('使用 Apple 继续', 'Continuar con Apple'),
  'The email or password is incorrect.': (
    '邮箱或密码不正确。',
    'El correo o la contraseña son incorrectos.',
  ),
  'An account already exists for this email.': (
    '该邮箱已注册账号。',
    'Ya existe una cuenta con ese correo.',
  ),
  'Choose a stronger password.': (
    '请选择更安全的密码。',
    'Elige una contraseña más segura.',
  ),
  'Check your internet connection and try again.': (
    '请检查网络连接后重试。',
    'Revisa tu conexión e inténtalo de nuevo.',
  ),
  'Too many attempts. Please wait and try again.': (
    '尝试次数过多，请稍后重试。',
    'Demasiados intentos. Espera y vuelve a intentarlo.',
  ),
  'Google sign-in was cancelled.': (
    '已取消 Google 登录。',
    'Se canceló el inicio de sesión con Google.',
  ),
  'This sign-in method is not enabled in Firebase.': (
    'Firebase 尚未启用此登录方式。',
    'Este método de acceso no está habilitado en Firebase.',
  ),
  'Authentication failed. Please try again.': (
    '身份验证失败，请重试。',
    'No se pudo autenticar. Inténtalo de nuevo.',
  ),
  'Something went wrong. Please try again.': (
    '发生错误，请重试。',
    'Algo salió mal. Inténtalo de nuevo.',
  ),
  'Could not sign in with Google. Please try again.': (
    '无法使用 Google 登录，请重试。',
    'No se pudo iniciar sesión con Google. Inténtalo de nuevo.',
  ),
  'Could not sign in with Apple. Please try again.': (
    '无法使用 Apple 登录，请重试。',
    'No se pudo iniciar sesión con Apple. Inténtalo de nuevo.',
  ),
  'Check your email': ('请查收邮件', 'Revisa tu correo'),
  'If an account exists for {v0}, Firebase will send an email containing a password reset link. Delivery may take a few minutes.':
      (
        '如果 {v0} 已注册，Firebase 会向该邮箱发送密码重置链接。邮件可能需要几分钟送达。',
        'Si existe una cuenta para {v0}, Firebase enviará un correo con un enlace para restablecer la contraseña. Puede tardar unos minutos.',
      ),
  'Open the link in the email, choose a new password, then return to SafeSpot and log in with your new password.':
      (
        '打开邮件中的链接，设置新密码，然后返回 SafeSpot 使用新密码登录。',
        'Abre el enlace del correo, elige una contraseña nueva y vuelve a SafeSpot para iniciar sesión.',
      ),
  'Look for an email from noreply@safespot-38924.firebaseapp.com. Check spam or junk if it is missing. If you find it there, mark it as not spam to help future delivery to your mailbox.':
      (
        '请查找 noreply@safespot-38924.firebaseapp.com 发来的邮件。若未收到，请检查垃圾邮件；如在那里找到，请标记为“非垃圾邮件”。',
        'Busca un correo de noreply@safespot-38924.firebaseapp.com. Si no aparece, revisa la carpeta de spam y márcalo como correo deseado si lo encuentras allí.',
      ),
  'Use the most recent reset email. If the link has expired or was already used, wait a minute before requesting another one. Never share your reset link.':
      (
        '请使用最新的重置邮件。链接过期或已被使用时，请等待一分钟再申请。不要分享重置链接。',
        'Usa el correo de restablecimiento más reciente. Si el enlace caducó o ya se usó, espera un minuto antes de solicitar otro. Nunca lo compartas.',
      ),
  'Back to log in': ('返回登录', 'Volver al inicio de sesión'),
  'Reset password by email': ('通过邮件重置密码', 'Restablecer contraseña por correo'),
  'Enter your account email and we will email you a secure link to choose a new password.':
      (
        '请输入账号邮箱，我们将发送安全链接供你设置新密码。',
        'Introduce el correo de tu cuenta y te enviaremos un enlace seguro para elegir una contraseña nueva.',
      ),
  'Email reset link': ('发送重置链接', 'Enviar enlace'),
  'Please wait {v0} seconds before requesting another email. Check your inbox and spam folder first.':
      (
        '请等待 {v0} 秒再申请邮件，并先检查收件箱和垃圾邮件。',
        'Espera {v0} segundos antes de solicitar otro correo. Revisa primero la bandeja de entrada y el spam.',
      ),
  'The request took too long to confirm. It may still arrive. Check your email, then wait a minute before trying again.':
      (
        '请求确认超时，但邮件仍可能送达。请检查邮箱，等待一分钟后再试。',
        'La solicitud tardó demasiado en confirmarse, pero el correo aún puede llegar. Revísalo y espera un minuto antes de intentarlo de nuevo.',
      ),
  'Firebase has temporarily limited reset emails. Please wait at least 5 minutes before trying again. If this continues, contact support.':
      (
        'Firebase 暂时限制了重置邮件。请至少等待 5 分钟；如仍有问题，请联系支持。',
        'Firebase limitó temporalmente los correos de restablecimiento. Espera al menos 5 minutos. Si continúa, contacta con soporte.',
      ),
  'Password reset is currently unavailable. Please contact support.': (
    '密码重置暂不可用，请联系支持。',
    'El restablecimiento no está disponible. Contacta con soporte.',
  ),
  'The email service could not complete the request. Please try again later or contact support.':
      (
        '邮件服务未能完成请求，请稍后重试或联系支持。',
        'El servicio de correo no pudo completar la solicitud. Inténtalo más tarde o contacta con soporte.',
      ),
  'Could not send the reset email. Please try again.': (
    '无法发送重置邮件，请重试。',
    'No se pudo enviar el correo. Inténtalo de nuevo.',
  ),
  'Cancel': ('取消', 'Cancelar'),
  'Close': ('关闭', 'Cerrar'),
  'Done': ('完成', 'Listo'),
  'Retry': ('重试', 'Reintentar'),
  'Sending…': ('正在发送…', 'Enviando…'),
  'Sending...': ('正在发送…', 'Enviando…'),
  'Home': ('首页', 'Inicio'),
  'Map': ('地图', 'Mapa'),
  'Profile': ('个人资料', 'Perfil'),
  'Admin Home': ('管理者首页', 'Inicio de administración'),
  'My reports': ('我的举报', 'Mis reportes'),
  'Account type': ('账号类型', 'Tipo de cuenta'),
  'Administrator': ('管理者', 'Administrador'),
  'Administrator access': ('管理者权限', 'Permisos de administrador'),
  'SafeSpot user': ('SafeSpot 用户', 'Usuario de SafeSpot'),
  'Log out': ('退出登录', 'Cerrar sesión'),
  'Help keep your community safe': (
    '一起守护社区安全',
    'Ayuda a mantener segura tu comunidad',
  ),
  'Keep your community safe': ('守护你的社区安全', 'Mantén segura tu comunidad'),
  'Report a safety concern in your area.': (
    '举报你所在地区的安全隐患。',
    'Reporta un riesgo de seguridad en tu zona.',
  ),
  'Review reports and support your local community.': (
    '查看举报，为社区提供支持。',
    'Revisa reportes y apoya a tu comunidad.',
  ),
  'Report a Concern': ('举报安全隐患', 'Reportar un incidente'),
  'Send Notification': ('发送通知', 'Enviar notificación'),
  'How it works': ('使用说明', 'Cómo funciona'),
  'Share details with the right team.': (
    '将详情分享给相关团队。',
    'Comparte los detalles con el equipo adecuado.',
  ),
  'Need support?': ('需要帮助？', '¿Necesitas ayuda?'),
  'Find guidance and local resources.': (
    '查看指引和本地资源。',
    'Encuentra orientación y recursos locales.',
  ),
  'Review, remove flags or extend expired reports': (
    '查看、移除旗帜或延长已过期的举报',
    'Revisa, retira banderas o amplía reportes caducados',
  ),
  'Notifications': ('通知', 'Notificaciones'),
  'Notifications unavailable': ('通知暂不可用', 'Notificaciones no disponibles'),
  'Reconnecting…': ('正在重新连接…', 'Reconectando…'),
  '{v0} You can keep using the app.': (
    '{v0} 你仍可继续使用应用。',
    '{v0} Puedes seguir usando la aplicación.',
  ),
  'Community map': ('社区地图', 'Mapa de la comunidad'),
  'Drag to explore anywhere. Location is optional and private.': (
    '拖动地图探索各地。定位可选，且不会公开你的实时位置。',
    'Arrastra para explorar cualquier zona. Tu ubicación es opcional y privada.',
  ),
  'Show the map around you?': ('显示你附近的地图？', '¿Mostrar el mapa de tu zona?'),
  'Allow location access to see nearby streets, or browse without it.': (
    '允许定位以查看附近街道，也可以不使用定位浏览。',
    'Permite la ubicación para ver calles cercanas o explora sin ella.',
  ),
  'Use my location': ('使用我的位置', 'Usar mi ubicación'),
  'Finding location…': ('正在获取位置…', 'Buscando ubicación…'),
  'Browse without location': ('不使用定位浏览', 'Explorar sin ubicación'),
  'Center on my location': ('回到我的位置', 'Centrar en mi ubicación'),
  'Hide my location': ('隐藏我的位置', 'Ocultar mi ubicación'),
  'Your approximate location': ('你的大致位置', 'Tu ubicación aproximada'),
  'Zoom in': ('放大', 'Acercar'),
  'Zoom out': ('缩小', 'Alejar'),
  'Reset map view': ('重置地图视图', 'Restablecer vista'),
  'Drop a flag': ('插旗举报', 'Colocar bandera'),
  'Cancel pin': ('取消插旗', 'Cancelar bandera'),
  'Tap the incident location on the map, then choose what happened.': (
    '点击地图上的事发位置，再选择发生了什么。',
    'Toca el lugar del incidente en el mapa y elige lo ocurrido.',
  ),
  'Zoomed in. Tap the precise incident location to place your flag.': (
    '已放大地图，请点击准确的事发位置插旗。',
    'Mapa ampliado. Toca el lugar exacto del incidente para colocar la bandera.',
  ),
  'Flag published for 1 hour. You can extend it in My reports after it expires.':
      (
        '旗帜已发布，有效期一小时。过期后可在“我的举报”中延长。',
        'Bandera publicada durante 1 hora. Puedes ampliarla en Mis reportes cuando caduque.',
      ),
  'Choose location or browse manually to load reports': (
    '选择定位或手动浏览以加载举报',
    'Elige ubicación o explora manualmente para cargar reportes',
  ),
  'Loading community reports…': ('正在加载社区举报…', 'Cargando reportes…'),
  '{v0} active reports in view · not verified': (
    '当前区域有 {v0} 条有效举报 · 未经核实',
    '{v0} reportes activos en la vista · sin verificar',
  ),
  'Live reports are unavailable or may be incomplete. {v0}': (
    '实时举报暂不可用或可能不完整。{v0}',
    'Los reportes en directo no están disponibles o pueden estar incompletos. {v0}',
  ),
  'Some map tiles could not load. Check your connection.': (
    '部分地图无法加载，请检查网络。',
    'No se pudieron cargar partes del mapa. Revisa tu conexión.',
  ),
  'Map credits: https://www.openstreetmap.org/copyright': (
    '地图版权：https://www.openstreetmap.org/copyright',
    'Créditos: https://www.openstreetmap.org/copyright',
  ),
  'OpenStreetMap contributors': (
    'OpenStreetMap 贡献者',
    'Colaboradores de OpenStreetMap',
  ),
  'Homicide': ('凶杀', 'Homicidio'),
  'Accident': ('意外事故', 'Accidente'),
  'Fight': ('斗殴', 'Pelea'),
  'Drugs': ('毒品相关', 'Drogas'),
  'Fire': ('火灾', 'Incendio'),
  'Other': ('其他', 'Otro'),
  'Reported: {v0}': ('举报：{v0}', 'Reporte: {v0}'),
  'Reported {v0} · {v1} m advisory area': (
    '举报：{v0} · {v1} 米警示范围',
    'Reporte: {v0} · zona orientativa de {v1} m',
  ),
  'Community report — not independently verified. The {v0} m circle is an advisory area, not an exact danger boundary.':
      (
        '社区举报，未经独立核实。{v0} 米圆圈仅为警示范围，不代表准确的危险边界。',
        'Reporte comunitario sin verificación independiente. El círculo de {v0} m es orientativo, no un límite exacto del peligro.',
      ),
  'Reported at: {v0}': ('举报时间：{v0}', 'Fecha del reporte: {v0}'),
  'Last confirmed at: {v0}': ('最近确认时间：{v0}', 'Última confirmación: {v0}'),
  'Extensions: {v0}': ('续期次数：{v0}', 'Ampliaciones: {v0}'),
  'Expires: {v0}': ('到期时间：{v0}', 'Caduca: {v0}'),
  'Expired: {v0}': ('已到期：{v0}', 'Caducó: {v0}'),
  'Removed: {v0}': ('移除时间：{v0}', 'Retirada: {v0}'),
  'Times are shown in your device’s local time.': (
    '所有时间均按你设备的本地时区显示。',
    'Las horas se muestran en la zona horaria local de tu dispositivo.',
  ),
  'Details': ('具体内容', 'Detalles'),
  'Details (optional)': ('具体描述（选填）', 'Detalles (opcional)'),
  'No additional details provided.': (
    '举报者未填写更多内容。',
    'No se proporcionaron más detalles.',
  ),
  'What happened here?': ('这里发生了什么？', '¿Qué ocurrió aquí?'),
  'Your report is visible to other signed-in users. A {v0} m advisory circle lasts for 1 hour. Reports are community-submitted, not verified. SafeSpot is not an emergency service.':
      (
        '你的举报对其他已登录用户可见。{v0} 米警示圈有效期一小时。社区举报未经核实，SafeSpot 不提供紧急救援服务。',
        'Tu reporte será visible para otros usuarios registrados. El círculo orientativo de {v0} m dura 1 hora. Los reportes comunitarios no están verificados. SafeSpot no es un servicio de emergencias.',
      ),
  'Do not include names, contact details or accusations about people.': (
    '请勿填写姓名、联系方式或针对个人的指控。',
    'No incluyas nombres, datos de contacto ni acusaciones contra personas.',
  ),
  'Choose what happened before publishing.': (
    '请先选择事件类型再发布。',
    'Elige lo ocurrido antes de publicar.',
  ),
  'Keep details under 300 characters.': (
    '描述请勿超过 300 个字符。',
    'Limita los detalles a 300 caracteres.',
  ),
  'Publish flag': ('发布旗帜', 'Publicar bandera'),
  'Publishing…': ('正在发布…', 'Publicando…'),
  'Remove this flag?': ('确定移除这面旗帜？', '¿Retirar esta bandera?'),
  'The flag and circle will disappear from everyone’s map. Your record stays in My reports as Removed and cannot be extended.':
      (
        '旗帜和圆圈将从所有人的地图上消失。记录会在“我的举报”中保留为“已移除”，且不能续期。',
        'La bandera y el círculo desaparecerán del mapa de todos. El registro se conservará en Mis reportes como Retirada y no podrá ampliarse.',
      ),
  'Remove flag': ('移除旗帜', 'Retirar bandera'),
  'Removing…': ('正在移除…', 'Retirando…'),
  'Flag removed from the map. The record stays in My reports.': (
    '旗帜已从地图移除，记录保留在“我的举报”中。',
    'Bandera retirada del mapa. El registro se conserva en Mis reportes.',
  ),
  'Is the danger still present?': ('危险仍然存在吗？', '¿Sigue existiendo el peligro?'),
  'Extend this community report for 1 more hour only if the danger is still present. Everyone browsing this area will see it again.':
      (
        '只有危险仍然存在时，才将举报再延长一小时。浏览该区域的所有用户将重新看到它。',
        'Amplía el reporte otra hora solo si el peligro continúa. Todos los que exploren esta zona volverán a verlo.',
      ),
  'Danger still present': ('危险仍然存在', 'El peligro continúa'),
  'Flag extended for 1 hour.': ('旗帜已延长一小时。', 'Bandera ampliada 1 hora.'),
  'Extend for 1 hour': ('延长一小时', 'Ampliar 1 hora'),
  'Extending…': ('正在延长…', 'Ampliando…'),
  'Refresh reports': ('刷新举报', 'Actualizar reportes'),
  'Flags disappear from the map after 1 hour. Expired reports stay here. Only you can remove your flags or extend expired ones if the danger remains. Removed flags stay in history and cannot be extended.':
      (
        '旗帜一小时后从地图消失，过期记录仍保留。只有你能移除自己的旗帜，或在危险仍存在时延长过期旗帜。已移除的旗帜会保留记录，但无法续期。',
        'Las banderas desaparecen del mapa después de 1 hora. Los reportes caducados se conservan. Solo tú puedes retirar tus banderas o ampliarlas si el peligro continúa. Las retiradas permanecen en el historial y no pueden ampliarse.',
      ),
  'No reports yet. Drop a flag on the map to report a concern.': (
    '暂无举报，请在地图上插旗举报安全隐患。',
    'Todavía no hay reportes. Coloca una bandera en el mapa para reportar un incidente.',
  ),
  'Reported: {v0} · Extensions: {v1}': (
    '举报时间：{v0} · 续期次数：{v1}',
    'Reporte: {v0} · Ampliaciones: {v1}',
  ),
  'View on map': ('在地图上查看', 'Ver en el mapa'),
  'Active': ('有效', 'Activo'),
  'Expired': ('已过期', 'Caducado'),
  'Removed': ('已移除', 'Retirada'),
  'The request took too long to confirm. It may still complete. Check My reports before trying again.':
      (
        '请求确认超时，但仍可能完成。请先检查“我的举报”再重试。',
        'La solicitud tardó demasiado en confirmarse, pero aún puede completarse. Revisa Mis reportes antes de intentarlo otra vez.',
      ),
  'This change is not allowed. Only the reporter can remove a flag or extend it after it expires. Try refreshing your reports.':
      (
        '无法执行此操作。只有原举报者能移除旗帜或在过期后续期，请刷新举报记录。',
        'Esta acción no está permitida. Solo el autor puede retirar una bandera o ampliarla cuando caduque. Actualiza tus reportes.',
      ),
  'Please log in again to use community reports.': (
    '请重新登录后使用社区举报。',
    'Vuelve a iniciar sesión para usar los reportes comunitarios.',
  ),
  'Reports are not ready yet. Please try again shortly.': (
    '举报服务尚未就绪，请稍后重试。',
    'Los reportes todavía no están disponibles. Inténtalo en breve.',
  ),
  'Reports cannot connect right now. Check your connection and try again.': (
    '暂时无法连接举报服务，请检查网络后重试。',
    'No se puede conectar con los reportes. Revisa tu conexión e inténtalo de nuevo.',
  ),
  'Could not update reports. Please check your connection and try again.': (
    '无法更新举报，请检查网络后重试。',
    'No se pudieron actualizar los reportes. Revisa tu conexión e inténtalo de nuevo.',
  ),
  'Could not update reports. Refresh and try again. Only expired flags can be extended.':
      (
        '无法更新举报，请刷新后重试。只能延长已过期的旗帜。',
        'No se pudieron actualizar los reportes. Actualiza e inténtalo de nuevo. Solo se pueden ampliar banderas caducadas.',
      ),
  'Location access wasn’t allowed. You can still browse the map.': (
    '未获准使用定位，你仍可浏览地图。',
    'No se permitió el acceso a la ubicación. Puedes seguir explorando el mapa.',
  ),
  'Location access is blocked. You can enable it in your device or browser settings, or browse without it.':
      (
        '定位已被禁用，可在设备或浏览器设置中启用，也可不使用定位浏览。',
        'El acceso a la ubicación está bloqueado. Puedes activarlo en los ajustes del dispositivo o navegador, o explorar sin él.',
      ),
  'Location services are turned off. You can turn them on or browse without location.':
      (
        '定位服务已关闭，可开启定位或继续手动浏览。',
        'Los servicios de ubicación están desactivados. Actívalos o explora sin ubicación.',
      ),
  'We couldn’t find your location in time. Try again or browse without location.':
      (
        '未能及时获取你的位置，请重试或不使用定位浏览。',
        'No pudimos obtener tu ubicación a tiempo. Inténtalo de nuevo o explora sin ubicación.',
      ),
  'Your location is unavailable right now. You can still browse the map.': (
    '暂时无法获取位置，你仍可浏览地图。',
    'Tu ubicación no está disponible ahora. Puedes seguir explorando el mapa.',
  ),
  'Live location is unavailable. You can still browse and report manually.': (
    '实时定位暂不可用，你仍可手动浏览和举报。',
    'La ubicación en directo no está disponible. Puedes explorar y reportar manualmente.',
  ),
  'Notifications are temporarily unavailable. We’ll reconnect automatically.': (
    '通知暂不可用，我们会自动重新连接。',
    'Las notificaciones no están disponibles temporalmente. Nos reconectaremos automáticamente.',
  ),
  'Notifications aren’t available for this account. Please contact support.': (
    '此账号暂无法使用通知，请联系支持。',
    'Las notificaciones no están disponibles para esta cuenta. Contacta con soporte.',
  ),
  'Could not connect to notifications. Please try again.': (
    '无法连接通知服务，请重试。',
    'No se pudo conectar con las notificaciones. Inténtalo de nuevo.',
  ),
  'Could not load notifications': (
    '无法加载通知',
    'No se pudieron cargar las notificaciones',
  ),
  'Still connecting': ('仍在连接中', 'Conectando'),
  'Check your connection and try again. You can go back to keep using SafeSpot.':
      (
        '请检查网络后重试，你可以返回并继续使用 SafeSpot。',
        'Revisa tu conexión e inténtalo de nuevo. Puedes volver y seguir usando SafeSpot.',
      ),
  'No notifications yet': ('暂无通知', 'Todavía no hay notificaciones'),
  'SafeSpot updates will appear here.': (
    'SafeSpot 的通知将在这里显示。',
    'Las novedades de SafeSpot aparecerán aquí.',
  ),
  'The message is available, but its read status could not sync yet.': (
    '消息可正常查看，但已读状态暂未同步。',
    'El mensaje está disponible, pero su estado de lectura todavía no se pudo sincronizar.',
  ),
  'From:': ('来自：', 'De:'),
  'Send notification': ('发送通知', 'Enviar notificación'),
  'Recipients': ('接收对象', 'Destinatarios'),
  'Title': ('标题', 'Título'),
  'Message': ('消息内容', 'Mensaje'),
  'SafeSpot version update': ('SafeSpot 版本更新', 'Actualización de SafeSpot'),
  'Describe what changed in this version...': (
    '描述此版本的更新内容…',
    'Describe los cambios de esta versión…',
  ),
  'Enter a notification title': ('请输入通知标题', 'Introduce un título'),
  'Enter a message': ('请输入消息内容', 'Introduce un mensaje'),
  'Could not load accounts. Check your connection and try again.': (
    '无法加载账号，请检查网络后重试。',
    'No se pudieron cargar las cuentas. Revisa tu conexión e inténtalo de nuevo.',
  ),
  'Retry loading accounts': ('重新加载账号', 'Volver a cargar cuentas'),
  'Select at least one account.': (
    '请至少选择一个账号。',
    'Selecciona al menos una cuenta.',
  ),
  'No matching recipients were found.': (
    '未找到符合条件的接收者。',
    'No se encontraron destinatarios coincidentes.',
  ),
  'Could not send this notification. Check your connection and try again.': (
    '无法发送通知，请检查网络后重试。',
    'No se pudo enviar la notificación. Revisa tu conexión e inténtalo de nuevo.',
  ),
  'Sent to {v0} account(s).': ('已发送给 {v0} 个账号。', 'Enviado a {v0} cuenta(s).'),
  'All accounts': ('所有账号', 'Todas las cuentas'),
  'Regular accounts': ('学生／常规账号', 'Cuentas de estudiantes / usuarios'),
  'Administrators': ('管理者', 'Administradores'),
  'Selected accounts': ('指定账号', 'Cuentas seleccionadas'),
};
