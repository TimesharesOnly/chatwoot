require 'rails_helper'

RSpec.describe Internal::RemoveStaleContactsService do
  describe '#perform' do
    let(:account) { create(:account) }

    it 'does not delete contacts with conversations' do
      # Contact with NULL values and conversation
      contact1 = create(:contact, account: account, email: nil, phone_number: nil, identifier: nil, created_at: 31.days.ago)
      create(:conversation, contact: contact1)

      # Contact with empty strings and conversation
      contact2 = create(:contact, account: account, email: '', phone_number: '', identifier: '', created_at: 31.days.ago)
      create(:conversation, contact: contact2)

      service = described_class.new(account: account)
      expect { service.perform }.not_to change(Contact, :count)
    end

    it 'does not delete contacts with identification' do
      create(:contact, :with_email, account: account, phone_number: '', identifier: nil, created_at: 31.days.ago)
      create(:contact, :with_phone_number, account: account, email: nil, identifier: '', created_at: 31.days.ago)
      create(:contact, account: account, identifier: 'test123', created_at: 31.days.ago)

      create(:contact, :with_email, account: account, phone_number: '', identifier: nil, created_at: 31.days.ago)
      create(:contact, :with_phone_number, account: account, email: nil, identifier: nil, created_at: 31.days.ago)
      create(:contact, account: account, email: '', phone_number: nil, identifier: 'test1234', created_at: 31.days.ago)

      service = described_class.new(account: account)
      expect { service.perform }.not_to change(Contact, :count)
    end

    it 'deletes stale contacts' do
      create(:contact, account: account, created_at: 31.days.ago)
      create(:contact, account: account, created_at: 1.day.ago)

      service = described_class.new(account: account)
      expect { service.perform }.to change(Contact, :count).by(-1)
    end

    it 'removes the inbox links of deleted contacts' do
      stale = create(:contact, account: account, created_at: 31.days.ago)
      create(:contact_inbox, contact: stale)

      expect { described_class.new(account: account).perform }.to change(ContactInbox, :count).by(-1)
      expect(Contact.exists?(stale.id)).to be(false)
    end

    it 'keeps a contact that starts a conversation after its batch was selected' do
      inbox = create(:inbox, account: account)
      racer = create(:contact, account: account, created_at: 31.days.ago)
      racer_inbox = create(:contact_inbox, contact: racer, inbox: inbox)
      other = create(:contact, account: account, created_at: 31.days.ago)

      selected = account.contacts.stale_without_conversations(30.days.ago)
      allow(account.contacts).to receive(:stale_without_conversations).and_return(selected)
      allow(selected).to receive(:find_in_batches) do |**_options, &block|
        batch = [racer, other]
        # Simulates a visitor starting a chat between selection and deletion
        create(:conversation, account: account, contact: racer, inbox: inbox, contact_inbox: racer_inbox)
        block.call(batch)
      end

      described_class.new(account: account).perform

      expect(Contact.exists?(racer.id)).to be(true)
      expect(ContactInbox.exists?(racer_inbox.id)).to be(true)
      expect(Contact.exists?(other.id)).to be(false)
      expect(Conversation.where.missing(:contact)).to be_empty
    end
  end
end
