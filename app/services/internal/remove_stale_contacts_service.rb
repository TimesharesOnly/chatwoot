class Internal::RemoveStaleContactsService
  pattr_initialize [:account!]

  # Fork change (see upstream #13462): the batch is selected before it is deleted, so a visitor can start a
  # conversation in between. Re-checking in the DELETE itself keeps such a contact instead of orphaning
  # the new conversation.
  NO_CONVERSATIONS_SQL = 'NOT EXISTS (SELECT 1 FROM conversations WHERE conversations.contact_id = contacts.id)'.freeze

  def perform(batch_size = 1000)
    contacts_to_remove = @account.contacts.stale_without_conversations(30.days.ago)
    total_deleted = 0

    Rails.logger.info "[Internal::RemoveStaleContactsService] Starting removal of stale contacts for account #{@account.id}"

    contacts_to_remove.find_in_batches(batch_size: batch_size) do |batch|
      deleted = delete_batch(batch.map(&:id))
      total_deleted += deleted
      Rails.logger.info "[Internal::RemoveStaleContactsService] Deleted #{deleted} contacts (#{total_deleted} total) for account #{@account.id}"
    end
  end

  private

  def delete_batch(contact_ids)
    deleted = Contact.where(id: contact_ids).where(NO_CONVERSATIONS_SQL).delete_all
    # Only drop the inbox links of contacts that were actually deleted above
    ContactInbox.where(contact_id: contact_ids).where.not(contact_id: Contact.where(id: contact_ids).select(:id)).delete_all
    deleted
  end
end
