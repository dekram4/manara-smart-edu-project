import React, { useState, useEffect, useRef } from 'react';
import { STORAGE_KEYS, COLORS } from '../../constants';
import { getTeacherParents } from '../../utils/scope';
import { supabase } from '../../db/remoteSupabase';
import { MessageSquareText as IconMessageSquareText, Phone as IconPhone, Presentation as IconPresentation, ShieldCheck as IconShieldCheck, UserRound as IconUserRound, UsersRound as IconUsersRound, X as IconX } from 'lucide-react';

interface Message {
  id: string;
  senderId: string;
  senderName: string;
  senderRole: 'admin' | 'teacher' | 'parent';
  receiverId: string;
  receiverName: string;
  message: string;
  timestamp: string;
  read: boolean;
}

interface PrivateChatProps {
  currentUserId: string;
  currentUserName: string;
  currentUserRole: 'admin' | 'teacher' | 'parent';
  onClose: () => void;
}

type Contact = { id: string; name: string; role: 'admin' | 'teacher' | 'parent' };

const readLocalMessages = (): Message[] => {
  try {
    const parsed = JSON.parse(localStorage.getItem(STORAGE_KEYS.PRIVATE_MESSAGES) || '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
};

/** يدمج نسختين من الرسائل بالمعرّف؛ المقروءة في إحداهما مقروءة. */
const mergeMessages = (...lists: Message[][]): Message[] => {
  const byId = new Map<string, Message>();
  lists.flat().forEach(message => {
    if (!message || !message.id) return;
    const previous = byId.get(String(message.id));
    byId.set(String(message.id), previous
      ? { ...previous, ...message, read: Boolean(previous.read || message.read) }
      : message);
  });
  return Array.from(byId.values());
};

/**
 * المعلم طرفُ كل محادثة يدخلها: رسائل المعلم تُختم بمعرّفه (`teacherId`).
 *
 * الخادم لا يقبل من المعلم ولا يرسل إليه من جدول الرسائل إلا ما يحمل
 * معرّفه مالكاً، وكانت الرسائل بلا مالك — فلا تصل رسالة معلمٍ إلى الخادم،
 * ولا تصله رسالةُ أحدٍ إليه.
 */
const teacherPartyOf = (senderId: string, senderRole: string, receiverId: string, receiverRole: string) =>
  senderRole === 'teacher' ? senderId : receiverRole === 'teacher' ? receiverId : '';

const PrivateChat: React.FC<PrivateChatProps> = ({
  currentUserId,
  currentUserName,
  currentUserRole,
  onClose
}) => {
  const isParent = currentUserRole === 'parent';
  const [messages, setMessages] = useState<Message[]>([]);
  const [allMessages, setAllMessages] = useState<Message[]>([]);
  const [newMessage, setNewMessage] = useState('');
  const [contacts, setContacts] = useState<Contact[]>([]);
  const [selectedContact, setSelectedContact] = useState<{id: string, name: string, role: string} | null>(null);
  const [chatError, setChatError] = useState('');
  const messagesEndRef = useRef<HTMLDivElement>(null);
  const [adminContact, setAdminContact] = useState('');
  const serverMessages = useRef<Message[]>([]);

  useEffect(() => {
    loadAdminContact();
    if (!isParent) loadContacts();
    void refresh();
    const interval = window.setInterval(() => { void refresh(); }, 5000);
    return () => window.clearInterval(interval);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectedContact?.id]);

  useEffect(() => {
    scrollToBottom();
  }, [messages]);

  const scrollToBottom = () => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' });
  };

  const loadAdminContact = () => {
    const settings = JSON.parse(localStorage.getItem(STORAGE_KEYS.ADMIN_SETTINGS) || '{}');
    setAdminContact(settings.adminContactInfo || '');
  };

  const chooseContacts = (list: Contact[]) => {
    setContacts(list);
    if (list.length > 0 && !selectedContact) setSelectedContact(list[0]);
  };

  const loadContacts = () => {
    const contactsList: Contact[] = [];
    if (currentUserRole === 'admin') {
      const teachers = JSON.parse(localStorage.getItem(STORAGE_KEYS.TEACHERS) || '[]');
      teachers.forEach((teacher: any) => {
        contactsList.push({ id: teacher.id, name: teacher.name, role: 'teacher' });
      });
    } else if (currentUserRole === 'teacher') {
      contactsList.push({ id: 'admin', name: 'المشرف', role: 'admin' });
      // المعلم يتواصل مع أولياء الأمور الذين أنشأهم هو فقط
      const parents = JSON.parse(localStorage.getItem(STORAGE_KEYS.PARENTS) || '[]');
      getTeacherParents(parents, currentUserId).forEach((parent: any) => {
        contactsList.push({ id: parent.id, name: parent.name, role: 'parent' });
      });
    }
    chooseContacts(contactsList);
  };

  /**
   * الرسائل من الخادم مباشرةً، كل بضع ثوانٍ.
   *
   * لا تحديثَ دوريّاً للمزامنة، فكانت الرسالة الجديدة لا تظهر للطرف الآخر
   * حتى يعيد تحميل الصفحة. وولي الأمر يقرأ ويكتب عبر مساراته في الخادم:
   * لا يقرأ جدول الرسائل ولا المعلمين، ومعلّمه وحده طرفُ دردشته.
   */
  const refresh = async () => {
    try {
      if (isParent) {
        const response = await fetch('/api/parent/chat', { credentials: 'same-origin' });
        const result = await response.json().catch(() => ({}));
        if (!response.ok) {
          setChatError(result?.error || 'تعذّر تحميل الدردشة');
          return;
        }
        setChatError(result?.teacher ? '' : 'لا يوجد معلم مرتبط بحسابك بعد.');
        chooseContacts(result?.teacher ? [{ id: String(result.teacher.id), name: String(result.teacher.name), role: 'teacher' }] : []);
        serverMessages.current = Array.isArray(result?.messages) ? result.messages : [];
      } else {
        const result = await supabase.from('private_messages').select('id,data');
        if (!result.error && Array.isArray(result.data)) {
          serverMessages.current = result.data
            .map((row: any) => row?.data)
            .filter((message: any) => message && typeof message === 'object');
        }
      }
    } catch {
      // بلا شبكة: تبقى آخر نسخة.
    }
    showConversation();
  };

  const showConversation = () => {
    const combined = isParent
      ? serverMessages.current
      : mergeMessages(serverMessages.current, readLocalMessages());
    setAllMessages(combined);
    const contact = selectedContact;
    if (!contact) {
      setMessages([]);
      return;
    }
    const conversation = combined
      .filter(msg =>
        (msg.senderId === currentUserId && msg.receiverId === contact.id) ||
        (msg.senderId === contact.id && msg.receiverId === currentUserId))
      .sort((a, b) => new Date(a.timestamp).getTime() - new Date(b.timestamp).getTime());
    setMessages(conversation);

    const unread = conversation.filter(msg => msg.receiverId === currentUserId && !msg.read);
    if (!unread.length) return;
    if (isParent) {
      void fetch('/api/parent/chat/read', { method: 'POST', credentials: 'same-origin' });
      return;
    }
    // المقروءة تُكتب في التخزين فتُرسلها المزامنة؛ ومعها مالكُها المعلم.
    const readIds = new Set(unread.map(msg => String(msg.id)));
    const marked = unread.map(msg => ({
      ...msg,
      read: true,
      teacherId: (msg as any).teacherId || teacherPartyOf(msg.senderId, msg.senderRole, currentUserId, currentUserRole),
    }));
    const local = readLocalMessages().filter(msg => !readIds.has(String(msg.id)));
    localStorage.setItem(STORAGE_KEYS.PRIVATE_MESSAGES, JSON.stringify([...local, ...marked]));
  };

  const handleSendMessage = async (e: React.FormEvent) => {
    e.preventDefault();
    const text = newMessage.trim();
    if (!text || !selectedContact) return;

    if (isParent) {
      try {
        const response = await fetch('/api/parent/chat', {
          method: 'POST',
          credentials: 'same-origin',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ message: text }),
        });
        const result = await response.json().catch(() => ({}));
        if (!response.ok) {
          alert(result?.error || 'تعذّر إرسال الرسالة');
          return;
        }
      } catch {
        alert('تعذّر الاتصال بالخادم. تحقق من الإنترنت ثم حاول مرة أخرى.');
        return;
      }
      setNewMessage('');
      void refresh();
      return;
    }

    const message: Message & { teacherId?: string } = {
      id: Date.now().toString(),
      senderId: currentUserId,
      senderName: currentUserName,
      senderRole: currentUserRole,
      receiverId: selectedContact.id,
      receiverName: selectedContact.name,
      message: text,
      timestamp: new Date().toISOString(),
      read: false,
    };
    const teacherId = teacherPartyOf(currentUserId, currentUserRole, selectedContact.id, selectedContact.role);
    if (teacherId) message.teacherId = teacherId;

    localStorage.setItem(STORAGE_KEYS.PRIVATE_MESSAGES, JSON.stringify([...readLocalMessages(), message]));
    setNewMessage('');
    showConversation();
  };

  const getUnreadCount = (contactId: string) =>
    allMessages.filter(msg =>
      msg.senderId === contactId &&
      msg.receiverId === currentUserId &&
      !msg.read
    ).length;

  const getRoleIcon = (role: string) => {
    switch(role) {
      case 'admin': return <IconShieldCheck className="h-[1em] w-[1em]" aria-hidden="true" />;
      case 'teacher': return <IconPresentation className="h-[1em] w-[1em]" aria-hidden="true" />;
      case 'parent': return <IconUsersRound className="h-[1em] w-[1em]" aria-hidden="true" />;
      default: return <IconUserRound className="h-[1em] w-[1em]" aria-hidden="true" />;
    }
  };

  const getRoleLabel = (role: string) => {
    switch(role) {
      case 'admin': return 'المشرف';
      case 'teacher': return 'معلم';
      case 'parent': return 'ولي أمر';
      default: return '';
    }
  };

  return (
     <div className="dashboard-chat-overlay" style={styles.overlay}>
       <div className="dashboard-chat-container" style={styles.container} role="dialog" aria-modal="true" aria-label="الدردشة">
        {/* Header */}
         <div className="dashboard-chat-header" style={styles.header}>
          <h2 style={styles.headerTitle}>الدردشة الخاصة</h2>
          <button onClick={onClose} style={styles.closeButton}><IconX className="inline-block h-[1em] w-[1em] align-[-0.125em]" aria-hidden="true" /></button>
        </div>

         <div className="dashboard-chat-content" style={styles.content}>
          {/* Contacts Sidebar */}
           <div className="dashboard-chat-contacts" style={styles.sidebar}>
            <h3 style={styles.sidebarTitle}>جهات الاتصال</h3>
            
            {adminContact && currentUserRole === 'teacher' && (
              <div style={styles.contactInfoBox}>
                <div style={styles.contactInfoIcon}><IconPhone className="h-[1em] w-[1em]" aria-hidden="true" /></div>
                <div>
                  <div style={styles.contactInfoLabel}>رقم المشرف للتواصل</div>
                  <div style={styles.contactInfoValue}>{adminContact}</div>
                </div>
              </div>
            )}

            <div style={styles.contactsList}>
              {chatError && (
                <div style={{ padding: '12px', color: '#b91c1c', fontWeight: 700, fontSize: '13px' }}>{chatError}</div>
              )}
              {contacts.map(contact => {
                const unreadCount = getUnreadCount(contact.id);
                return (
                  <div
                    key={contact.id}
                    onClick={() => setSelectedContact(contact)}
                    style={{
                      ...styles.contactItem,
                      backgroundColor: selectedContact?.id === contact.id ? '#e0f2fe' : 'white',
                      borderColor: selectedContact?.id === contact.id ? '#0ea5e9' : '#e2e8f0'
                    }}
                  >
                    <div style={styles.contactIcon}>{getRoleIcon(contact.role)}</div>
                    <div style={styles.contactInfo}>
                      <div style={styles.contactName}>{contact.name}</div>
                      <div style={styles.contactRole}>{getRoleLabel(contact.role)}</div>
                    </div>
                    {unreadCount > 0 && (
                      <div style={styles.unreadBadge}>{unreadCount}</div>
                    )}
                  </div>
                );
              })}
            </div>
          </div>

          {/* Chat Area */}
           <div className="dashboard-chat-area" style={styles.chatArea}>
            {selectedContact ? (
              <>
                {/* Chat Header */}
                 <div className="dashboard-chat-header" style={styles.chatHeader}>
                  <div style={styles.chatHeaderIcon}>{getRoleIcon(selectedContact.role)}</div>
                  <div>
                    <div style={styles.chatHeaderName}>{selectedContact.name}</div>
                    <div style={styles.chatHeaderRole}>{getRoleLabel(selectedContact.role)}</div>
                  </div>
                </div>

                {/* Messages */}
                 <div className="dashboard-chat-messages" style={styles.messagesContainer}>
                  {messages.length === 0 ? (
                    <div style={styles.emptyMessages}>
                      <div style={styles.emptyIcon}><IconMessageSquareText className="inline-block h-[1em] w-[1em] align-[-0.125em]" aria-hidden="true" /></div>
                      <p style={styles.emptyText}>لا توجد رسائل بعد</p>
                      <p style={styles.emptySubtext}>ابدأ محادثة الآن!</p>
                    </div>
                  ) : (
                    messages.map(msg => (
                      <div
                        key={msg.id}
                        style={{
                          ...styles.messageWrapper,
                          justifyContent: msg.senderId === currentUserId ? 'flex-end' : 'flex-start'
                        }}
                      >
                        <div
                          style={{
                            ...styles.message,
                            backgroundColor: msg.senderId === currentUserId ? '#0ea5e9' : '#f1f5f9',
                            color: msg.senderId === currentUserId ? 'white' : '#334155',
                            borderRadius: msg.senderId === currentUserId ? '20px 20px 5px 20px' : '20px 20px 20px 5px'
                          }}
                        >
                          <div style={styles.messageText}>{msg.message}</div>
                          <div style={{
                            ...styles.messageTime,
                            color: msg.senderId === currentUserId ? 'rgba(255,255,255,0.8)' : '#94a3b8'
                          }}>
                            {new Date(msg.timestamp).toLocaleString('ar-SA', {
                              hour: '2-digit',
                              minute: '2-digit',
                              day: 'numeric',
                              month: 'short'
                            })}
                          </div>
                        </div>
                      </div>
                    ))
                  )}
                  <div ref={messagesEndRef} />
                </div>

                {/* Input */}
                 <form className="dashboard-chat-input" onSubmit={handleSendMessage} style={styles.inputForm}>
                  <input
                    type="text"
                    value={newMessage}
                    onChange={(e) => setNewMessage(e.target.value)}
                    placeholder="اكتب رسالتك هنا..."
                    style={styles.input}
                  />
                  <button type="submit" style={styles.sendButton}>
                    إرسال
                  </button>
                </form>
              </>
            ) : (
              <div style={styles.emptyMessages}>
                <div style={styles.emptyIcon}><IconMessageSquareText className="h-[1em] w-[1em]" aria-hidden="true" /></div>
                <p style={styles.emptyText}>اختر جهة اتصال للبدء</p>
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};

const styles: Record<string, React.CSSProperties> = {
  overlay: {
    position: 'fixed',
    top: 0,
    left: 0,
    right: 0,
    bottom: 0,
    backgroundColor: 'rgba(0,0,0,0.5)',
    display: 'flex',
    justifyContent: 'center',
    alignItems: 'center',
    zIndex: 1000,
  },
  container: {
    backgroundColor: 'white',
    borderRadius: '25px',
    width: '90%',
    maxWidth: '1100px',
    height: '80vh',
    display: 'flex',
    flexDirection: 'column',
    boxShadow: '0 20px 60px rgba(0,0,0,0.3)',
  },
  header: {
    padding: '20px 30px',
    borderBottom: '2px solid #e2e8f0',
    display: 'flex',
    justifyContent: 'space-between',
    alignItems: 'center',
    backgroundColor: '#f8fafc',
    borderRadius: '25px 25px 0 0',
  },
  headerTitle: {
    fontSize: '24px',
    fontWeight: 'bold',
    color: '#1e293b',
  },
  closeButton: {
    background: '#ef4444',
    color: 'white',
    border: 'none',
    borderRadius: '50%',
    width: '40px',
    height: '40px',
    fontSize: '20px',
    cursor: 'pointer',
    fontWeight: 'bold',
  },
  content: {
    display: 'flex',
    flex: 1,
    overflow: 'hidden',
  },
  sidebar: {
    width: '320px',
    borderRight: '2px solid #e2e8f0',
    padding: '20px',
    overflowY: 'auto',
    backgroundColor: '#f8fafc',
  },
  sidebarTitle: {
    fontSize: '18px',
    fontWeight: 'bold',
    color: '#475569',
    marginBottom: '15px',
  },
  contactInfoBox: {
    backgroundColor: '#dbeafe',
    padding: '15px',
    borderRadius: '15px',
    marginBottom: '20px',
    display: 'flex',
    gap: '12px',
    alignItems: 'center',
  },
  contactInfoIcon: {
    fontSize: '28px',
  },
  contactInfoLabel: {
    fontSize: '12px',
    color: '#1e40af',
    fontWeight: 'bold',
  },
  contactInfoValue: {
    fontSize: '16px',
    color: '#1e40af',
    fontWeight: 'bold',
    direction: 'ltr',
    textAlign: 'left',
  },
  contactsList: {
    display: 'flex',
    flexDirection: 'column',
    gap: '10px',
  },
  contactItem: {
    padding: '15px',
    borderRadius: '15px',
    border: '2px solid',
    cursor: 'pointer',
    display: 'flex',
    gap: '12px',
    alignItems: 'center',
    transition: 'all 0.2s',
  },
  contactIcon: {
    fontSize: '32px',
  },
  contactInfo: {
    flex: 1,
  },
  contactName: {
    fontSize: '16px',
    fontWeight: 'bold',
    color: '#1e293b',
  },
  contactRole: {
    fontSize: '13px',
    color: '#64748b',
  },
  unreadBadge: {
    backgroundColor: '#ef4444',
    color: 'white',
    borderRadius: '50%',
    width: '24px',
    height: '24px',
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
    fontSize: '12px',
    fontWeight: 'bold',
  },
  chatArea: {
    flex: 1,
    display: 'flex',
    flexDirection: 'column',
  },
  chatHeader: {
    padding: '20px',
    borderBottom: '2px solid #e2e8f0',
    display: 'flex',
    gap: '15px',
    alignItems: 'center',
    backgroundColor: 'white',
  },
  chatHeaderIcon: {
    fontSize: '40px',
  },
  chatHeaderName: {
    fontSize: '20px',
    fontWeight: 'bold',
    color: '#1e293b',
  },
  chatHeaderRole: {
    fontSize: '14px',
    color: '#64748b',
  },
  messagesContainer: {
    flex: 1,
    padding: '20px',
    overflowY: 'auto',
    backgroundColor: '#ffffff',
  },
  emptyMessages: {
    display: 'flex',
    flexDirection: 'column',
    alignItems: 'center',
    justifyContent: 'center',
    height: '100%',
    color: '#94a3b8',
  },
  emptyIcon: {
    fontSize: '64px',
    marginBottom: '15px',
  },
  emptyText: {
    fontSize: '18px',
    fontWeight: 'bold',
    marginBottom: '5px',
  },
  emptySubtext: {
    fontSize: '14px',
  },
  messageWrapper: {
    display: 'flex',
    marginBottom: '15px',
  },
  message: {
    maxWidth: '70%',
    padding: '12px 18px',
    wordWrap: 'break-word',
  },
  messageText: {
    fontSize: '15px',
    lineHeight: '1.5',
    marginBottom: '5px',
  },
  messageTime: {
    fontSize: '11px',
    textAlign: 'right',
  },
  inputForm: {
    padding: '20px',
    borderTop: '2px solid #e2e8f0',
    display: 'flex',
    gap: '15px',
    backgroundColor: '#f8fafc',
  },
  input: {
    flex: 1,
    padding: '15px 20px',
    borderRadius: '25px',
    border: '2px solid #e2e8f0',
    fontSize: '15px',
    outline: 'none',
  },
  sendButton: {
    padding: '15px 30px',
    backgroundColor: '#0ea5e9',
    color: 'white',
    border: 'none',
    borderRadius: '25px',
    fontSize: '16px',
    fontWeight: 'bold',
    cursor: 'pointer',
    transition: 'all 0.2s',
  },
};

export default PrivateChat;
